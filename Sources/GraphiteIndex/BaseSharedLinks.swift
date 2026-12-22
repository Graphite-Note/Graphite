/**
 * File: BaseSharedLinks.swift
 * ---------------------------
 * Layer: Index
 * Description: The vault's names and links in memory, loaded once for all the bases that ask about links and loaded
 *              again only when a file's name, aliases or links changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GRDB
import GraphiteCore
import Synchronization

/// The names and links every base of a vault shares. A run that asks about enough links takes them from here: the bases
/// of one note, which run at once, load them once between them, and a run after a save that changed no name and no link
/// takes what is loaded.
///
/// Never stale: the revision is read in the same transaction as the names and links, and `VaultIndex` writes a new one in
/// the transaction that changes them, so what is loaded answers for the index exactly while the two revisions are equal.
final class BaseSharedLinks: Sendable {
    /// How long the names and links stay after the last run that asked for them: the bases of a note, and the runs after a
    /// save or two, find them, and a vault nobody reads bases of holds nothing.
    static let keepingTime = Duration.seconds(10)

    private struct State {
        var loaded: (revision: Int64, links: BaseLinkMemory.LoadedLinks)?
        var loadCount = 0
        var lettingGo: Task<Void, Never>?
    }

    /// Held while the names and links load, so the bases that ask meanwhile wait for the one load. The load reads on a
    /// connection of its own and asks nothing of this object, so it always ends.
    private let state = Mutex(State())
    private let keepingTime: Duration

    init(keepingTime: Duration = BaseSharedLinks.keepingTime) {
        self.keepingTime = keepingTime
    }

    /// How often the names and links were loaded, which a test counts.
    var loadCount: Int { state.withLock { state in state.loadCount } }
    /// Whether the names and links are in memory, which a test asks.
    var isHoldingLinks: Bool { state.withLock { state in state.loaded != nil } }

    /// The names and links as the index has them now.
    /// - Parameter read: Reads the index in one transaction; nil when that failed, and so is the answer.
    func links(reading read: ((Database) throws -> BaseLinkMemory.LoadedLinks) -> BaseLinkMemory.LoadedLinks?) -> BaseLinkMemory.LoadedLinks? {
        state.withLock { state in
            let links = read { database in
                let revision = try VaultIndex.namesAndLinksRevision(in: database)
                if let loaded = state.loaded, loaded.revision == revision { return loaded.links }
                state.loaded = nil // The older ones go before the newer ones load.
                let links = try BaseLinkMemory.LoadedLinks(database: database)
                state.loaded = (revision, links)
                state.loadCount += 1
                return links
            }
            state.lettingGo?.cancel()
            state.lettingGo = Task(priority: .utility) { [weak self, keepingTime] in
                do { try await Task.sleep(for: keepingTime) } catch { return } // Cancelled: asked for again meanwhile.
                self?.letGo()
            }
            return links
        }
    }

    private func letGo() {
        state.withLock { state in
            // Cancelled between the end of its sleep and here: a later run asked, and its own task lets go.
            guard !Task.isCancelled else { return }
            state.loaded = nil
            state.lettingGo = nil
        }
    }
}

extension VaultIndex {
    private static let namesAndLinksRevisionFact = "namesAndLinksRevision"

    /// A number that differs whenever a file's path, aliases, links or property links differ; 0 before the first change.
    static func namesAndLinksRevision(in database: Database) throws -> Int64 {
        try Int64.fetchOne(database.cachedStatement(sql: "SELECT value FROM index_facts WHERE name = ?"), arguments: [namesAndLinksRevisionFact]) ?? 0
    }

    /// Every transaction that changes a path, an alias, a link or a property link calls this before it ends. The number is a
    /// new random one, not the next, so an index emptied and filled again never comes back to one seen before.
    static func recordNamesOrLinksChange(in database: Database) throws {
        try database.cachedStatement(sql: "INSERT INTO index_facts (name, value) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value")
            .execute(arguments: [namesAndLinksRevisionFact, Int64.random(in: 1...Int64.max)])
    }

    /// A file's path, aliases, links and property links as the index has them, to compare before and after it is written.
    static func namesAndLinks(ofFileAt path: String, in database: Database) throws -> [String] {
        try String.fetchAll(database.cachedStatement(sql: """
            SELECT 'file' || path FROM files WHERE path = ?1
            UNION ALL SELECT 'alias' || alias FROM aliases WHERE path = ?1
            UNION ALL SELECT 'link' || isWiki || target FROM links WHERE source = ?1
            UNION ALL SELECT 'property' || target FROM property_links WHERE path = ?1
            ORDER BY 1
            """), arguments: [path])
    }
}
