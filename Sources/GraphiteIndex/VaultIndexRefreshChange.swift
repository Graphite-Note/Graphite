/**
 * File: VaultIndexRefreshChange.swift
 * -----------------------------------
 * Layer: Index
 * Description: What a refresh of some files changed in what the graph, the tag and property lists and
 *              the backlinks show, so a view that shows none of it does not read the vault again.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// What refreshing files changed in the index, as far as the vault-wide views can tell.
public struct IndexRefreshChange: Sendable, Equatable {
    /// A file came or went, or a file's links, tags or properties differ: the graph, the tag
    /// list and the property list are out of date. Typing in the body of a note changes none of it.
    public let changedStructure: Bool
    /// A file came or went, or its name or aliases differ: the notes that mention this one by
    /// name are out of date.
    public let changedNames: Bool
    /// Whether any row was written or removed. A sync that uploads a file, downloads it or sets its attributes reports it
    /// too, and leaves the index as it was: then nothing that shows the index has anything to read again.
    public let changedRows: Bool

    /// - Parameter changedRows: Left out, whatever else changed says it: a changed structure or name is a changed row.
    public init(changedStructure: Bool, changedNames: Bool, changedRows: Bool? = nil) {
        self.changedStructure = changedStructure
        self.changedNames = changedNames
        self.changedRows = changedRows ?? (changedStructure || changedNames)
    }
}

/// How often refreshes changed what the vault-wide views read of the index. The windows on one vault share the index, and
/// whichever refreshes a file first leaves nothing to find for the next: each window keeps the version it has shown.
public struct IndexFactsVersion: Sendable, Equatable {
    /// Moves with `IndexRefreshChange.changedStructure`.
    public internal(set) var structure = 0
    /// Moves with `IndexRefreshChange.changedNames`.
    public internal(set) var names = 0
    /// Moves with `IndexRefreshChange.changedRows`.
    public internal(set) var rows = 0

    public init() {}

    /// The later of the two, for refreshes that ended out of order.
    public func merged(with other: IndexFactsVersion) -> IndexFactsVersion {
        var latest = self
        latest.structure = max(structure, other.structure)
        latest.names = max(names, other.names)
        latest.rows = max(rows, other.rows)
        return latest
    }
}

extension VaultIndex {
    /// `refresh(paths:root:)`, saying what it changed. The facts of each file are read before
    /// and after in this one call of the index, so no other write falls between them. Reading
    /// them is a few lookups by path, where a view that read the vault again reads every row.
    public func refreshReportingChange(paths: [VaultPath], root: URL) throws -> IndexRefreshChange {
        let uniquePaths = Array(Set(paths))
        let before = try facts(of: uniquePaths)
        // What the files held before and after says more than that rows were written; with none written, both are the same.
        guard try refreshRows(paths: uniquePaths, root: root) else { return IndexRefreshChange(changedStructure: false, changedNames: false) }
        refreshedFactsVersion.rows += 1
        let after = try facts(of: uniquePaths)
        let change = IndexRefreshChange(changedStructure: before.structure != after.structure, changedNames: before.names != after.names, changedRows: true)
        if change.changedStructure { refreshedFactsVersion.structure += 1 }
        if change.changedNames { refreshedFactsVersion.names += 1 }
        return change
    }

    /// `refreshReportingChange(paths:root:)` for a window that has shown the index up to `shownVersion`: a change another
    /// window's refresh, or another part of the same window, took in first counts too.
    /// - Returns: What changed since `shownVersion`, and the version the window shows once it has taken the change in.
    public func refreshReportingChange(paths: [VaultPath], root: URL,
                                       since shownVersion: IndexFactsVersion) throws -> (change: IndexRefreshChange, version: IndexFactsVersion) {
        _ = try refreshReportingChange(paths: paths, root: root) // Its change is counted in the version.
        let version = refreshedFactsVersion
        return (IndexRefreshChange(changedStructure: version.structure != shownVersion.structure, changedNames: version.names != shownVersion.names,
                                   changedRows: version.rows != shownVersion.rows), version)
    }

    /// Whether a note with the size and date its row has holds other text than the row. A tool that keeps dates writes such
    /// a file, and so does a second change of the same length on a disk that keeps dates in whole seconds. A note that
    /// cannot be read as text now is left as it is known.
    func holdsOtherText(_ path: VaultPath, at location: URL, isNotDownloaded: Bool, writer: AtomicFileWriter) throws -> Bool {
        guard DocumentKind(path: path) == .markdown, !isNotDownloaded,
              let snapshot = try? writer.read(location, maximumBytes: Self.maximumIndexedNoteBytes), // See above.
              let text = String(data: snapshot.data, encoding: .utf8) else { return false }
        let storedText = try readThroughTheWriter { database in
            try String.fetchOne(database, sql: "SELECT body FROM search WHERE rowid = (SELECT rowid FROM files WHERE path = ?)", arguments: [path.rawValue])
        }
        return !text.utf8.elementsEqual((storedText ?? "").utf8)
    }

    /// Everything the vault-wide views read of these files, as text to compare.
    private func facts(of paths: [VaultPath]) throws -> (structure: [String], names: [String]) {
        try readThroughTheWriter { database in
            // A removed folder takes its files with it, which no listed path shows.
            let fileCount = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM files") ?? 0
            var structure = ["files:\(fileCount)"]
            var names: [String] = []
            for path in paths {
                let name = try String.fetchOne(database, sql: "SELECT basename FROM files WHERE path = ?", arguments: [path.rawValue])
                let existence = name == nil ? "absent" : "present"
                structure.append(contentsOf: [path.rawValue, existence])
                names.append(contentsOf: [path.rawValue, existence, name ?? ""])
                // Links resolve through aliases, so the graph changes with them too.
                let aliases = try String.fetchAll(database, sql: "SELECT alias FROM aliases WHERE path = ? ORDER BY alias", arguments: [path.rawValue])
                names.append(contentsOf: aliases)
                structure.append(contentsOf: aliases)
                structure.append(contentsOf: try String.fetchAll(database, sql: """
                    SELECT target || char(31) || isWiki || char(31) || isEmbed FROM links WHERE source = ? ORDER BY 1
                    """, arguments: [path.rawValue]))
                structure.append(contentsOf: try String.fetchAll(database, sql: "SELECT tag FROM tags WHERE path = ? ORDER BY tag", arguments: [path.rawValue]))
                structure.append(contentsOf: try String.fetchAll(database, sql: """
                    SELECT key || char(31) || node FROM properties WHERE path = ? ORDER BY position
                    """, arguments: [path.rawValue]))
                structure.append(contentsOf: try String.fetchAll(database, sql: "SELECT target FROM property_links WHERE path = ? ORDER BY target", arguments: [path.rawValue]))
                // Where the groups of rows end, so one file's last row cannot be taken for the next one's first.
                structure.append("")
            }
            return (structure, names)
        }
    }
}
