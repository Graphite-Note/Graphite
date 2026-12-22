/**
 * File: VaultHeadingSearch.swift
 * ------------------------------
 * Layer: Index
 * Description: The headings of the vault's notes that hold what the quick switcher's field says, so a heading is found
 *              without typing "#".
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Headings that hold every word of `query`, best match first: a heading the letters match in a row and near its start
    /// leads (`FuzzyMatcher`), a shorter heading before a longer one. Nothing for a query shorter than two letters.
    /// - Parameter limit: The most headings returned.
    public nonisolated func quickSwitcherHeadings(for query: String, limit: Int = 12) async throws -> [QuickSwitcherHeadingMatch] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let words = trimmedQuery.split(separator: " ").map(String.init)
        guard trimmedQuery.count >= 2, limit > 0 else { return [] }
        // LIKE ignores the case of ASCII letters only, so a heading with others is compared folded, as `FuzzyMatcher` reads it.
        let condition = words.map { _ in
            "(heading LIKE ? ESCAPE '\\' OR (length(CAST(heading AS BLOB)) > length(heading) AND \(FoldedTextFunction.name)(heading) LIKE ? ESCAPE '\\'))"
        }.joined(separator: " AND ")
        let arguments = words.flatMap { word in Array(repeating: "%" + Self.escapedForLike(VaultNameMatching.folded(word)) + "%", count: 2) }
        // Which headings reach the ranking goes by how much of them the query is, so a word many headings hold
        // still leads to the heading that says just that.
        let closeness = "CASE WHEN heading LIKE ? ESCAPE '\\' THEN 0 WHEN heading LIKE ? ESCAPE '\\' THEN 1 ELSE 2 END, length(heading), rowid"
        let wholeQuery = Self.escapedForLike(VaultNameMatching.folded(trimmedQuery))
        let candidateLimit = max(limit * 8, 100)
        return try await readOnAReader { database in
            let bound = (arguments + [wholeQuery, wholeQuery + "%"]).map { argument in argument as any DatabaseValueConvertible } + [candidateLimit]
            let rows = try Row.fetchAll(database, sql: "SELECT heading, path FROM headings WHERE \(condition) ORDER BY \(closeness) LIMIT ?",
                                        arguments: StatementArguments(bound))
            var matches: [QuickSwitcherHeadingMatch] = []
            var seenIdentifiers: Set<String> = [] // A note can hold one heading twice; one match each.
            for (rowPosition, row) in rows.enumerated() {
                if rowPosition.isMultiple(of: 64) { try Task.checkCancellation() }
                let heading: String = row["heading"]
                let pathText: String = row["path"]
                guard let path = try? VaultPath(pathText) else { continue } // A path the index holds that no longer reads as one is skipped.
                guard seenIdentifiers.insert(pathText + "#" + heading).inserted else { continue }
                let match = FuzzyMatcher.match(trimmedQuery, in: heading)
                matches.append(QuickSwitcherHeadingMatch(path: path, heading: heading, score: (match?.score ?? 0) - Double(heading.count) * 0.01,
                                                         matchedRanges: match?.matchedRanges ?? []))
            }
            return Array(matches.sorted { left, right in
                left.score != right.score ? left.score > right.score : left.id < right.id
            }.prefix(limit))
        }
    }
}

/// `graphite_folded_text(text)` for SQLite: the text without its capitals and accents, for comparing text outside ASCII.
enum FoldedTextFunction {
    static let name = "graphite_folded_text"
    static let function = DatabaseFunction(name, argumentCount: 1, pure: true) { values in
        String.fromDatabaseValue(values[0]).map(VaultNameMatching.folded)
    }
}
