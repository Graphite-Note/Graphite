/**
 * File: BacklinkSourceBatches.swift
 * ---------------------------------
 * Layer: Index
 * Description: The notes linking to any of many files, read together for a folder's move, and the query of link rows
 *              that one file's backlinks share with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import GRDB
import GraphiteCore

extension VaultIndex {
    /// A wikilink with code or HTML in its alias is a link now (HUNT-648), which an index made before does not have: a rename
    /// would go on leaving it out. Only the notes that may hold one, and the canvases, whose text is not kept for search, are
    /// read again on the next scan.
    static func registerCodeInAliasesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("code-in-link-aliases-14") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path LIKE '%.canvas'
                  OR rowid IN (SELECT rowid FROM search WHERE body LIKE '%[[%|%`%]]%' OR body LIKE '%[[%|%<%]]%')
                """)
        }
    }

    /// The notes with a link that reaches any of `destinations`, read in one pass for a folder's move: each written
    /// target is resolved once per folder and link kind, however many of the destinations it might name. Asked file by
    /// file, a folder of 3,210 notes in a vault of 32,000 took about three minutes before anything moved (2026-12-14).
    static func backlinkSources(toAnyOf destinations: Set<VaultPath>, includesPropertyLinks: Bool, in database: Database) throws -> Set<VaultPath> {
        let destinationKeys = Set(destinations.map { destination in foldedKey(destination.rawValue) })
        var sources: Set<VaultPath> = []
        var resolvedTargets: [String: String?] = [:]
        // A few hundred files a query keeps the statement within SQLite's limit on its arguments.
        let sortedDestinations = destinations.sorted()
        for groupStart in stride(from: 0, to: sortedDestinations.count, by: destinationsReadTogether) {
            let group = sortedDestinations[groupStart..<min(groupStart + destinationsReadTogether, sortedDestinations.count)]
            var candidateTargets: [String] = [], relativeEndings: Set<String> = []
            for destination in group {
                candidateTargets += try foldedLinkTargetCandidates(for: destination, in: database)
                relativeEndings.formUnion([destination.name, destination.stem].map { fileName in "%/" + escapedForLike(foldedKey(fileName)) })
            }
            let (sql, arguments) = linkRowsQuery(candidateTargets: Array(Set(candidateTargets)).sorted(), relativeEndings: relativeEndings.sorted(),
                                                 includesPropertyLinks: includesPropertyLinks)
            for row in try Row.fetchAll(database, sql: sql, arguments: arguments) {
                let source = try VaultPath(row["source"] as String)
                guard !sources.contains(source) else { continue }
                let target: String = row["target"], isWiki: Bool = row["isWiki"]
                let targetKey = foldedKey(target)
                if destinationKeys.contains(targetKey) || (target.hasPrefix("/") && destinationKeys.contains(foldedKey(String(target.dropFirst())))) {
                    sources.insert(source)
                    continue
                }
                let cacheKey = (isWiki ? "w" : "m") + source.parent.rawValue + "\u{0}" + target
                let resolvedKey: String?
                if let cached = resolvedTargets[cacheKey] {
                    resolvedKey = cached
                } else {
                    resolvedKey = try resolvedPaths(target, from: source, isWiki: isWiki, in: database).first.map { path in foldedKey(path.rawValue) }
                    resolvedTargets[cacheKey] = resolvedKey
                }
                if let resolvedKey, destinationKeys.contains(resolvedKey) { sources.insert(source) }
            }
        }
        return sources
    }

    /// How many destinations one query of `backlinkSources(toAnyOf:)` looks for.
    static let destinationsReadTogether = 200

    /// The rows of links, and of property links when asked, whose target is among the candidates or is a relative path
    /// with one of the endings.
    static func linkRowsQuery(candidateTargets: [String], relativeEndings: [String], includesPropertyLinks: Bool) -> (String, StatementArguments) {
        let targetCondition = "folded_target IN (\(databaseQuestionMarks(count: candidateTargets.count)))"
            + " OR (folded_target >= '.' AND folded_target < '/' AND (" + relativeEndings.map { _ in "folded_target LIKE ? ESCAPE '\\'" }.joined(separator: " OR ") + "))"
        let targetArguments = StatementArguments(candidateTargets) + StatementArguments(relativeEndings)
        var sql = "SELECT DISTINCT source, target, isWiki FROM links WHERE \(targetCondition)"
        var arguments = targetArguments
        if includesPropertyLinks {
            // Property links are resolved as Wikilinks, which also find the written path of
            // a Markdown link: beside the note, from the vault root, or by name.
            sql += " UNION SELECT DISTINCT path, target, 1 FROM property_links WHERE \(targetCondition)"
            arguments += targetArguments
        }
        return (sql, arguments)
    }
}
