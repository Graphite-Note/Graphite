/**
 * File: SearchedNames.swift
 * -------------------------
 * Layer: Index
 * Description: The files whose names hold the texts of one search, from one reading of the index on names.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// The files whose names hold the texts of one search. They come from `files_folded_name`, which has
/// nothing but the names: reading them there takes a third of what reading them in `files` takes.
struct SearchedNames {
    /// A file listed first because its name holds every word.
    struct LeadingFile {
        let rowIdentifier: Int64
        let path: String
        let title: String
    }

    /// Up to this many rows are given to SQLite one by one; more are read in the order of the results.
    static let maximumListedRows = 1_000
    /// Notes before attachments, then the shorter names.
    private static let leadingOrder = "\(notesFirst(on: "path")), length(basename), basename, path"

    /// The set of no rows, covering every row of the index.
    let emptySet: SearchRowSet
    private let rowsByText: [String: SearchRowSet]

    /// Reads the names once for all of `texts`, folded as the index folds names. Nil when a set of rows does not help:
    /// when each text is in so many names that SQLite soon has a page of results by trying the files in order, or when
    /// the index's row identifiers are too large.
    init?(holding texts: Set<String>, in database: Database) throws {
        let maximumRowIdentifier = try Int64.fetchOne(database, sql: "SELECT max(rowid) FROM files") ?? 0
        guard maximumRowIdentifier <= SearchRowSet.maximumSupportedRowIdentifier else { return nil }
        emptySet = SearchRowSet(maximumRowIdentifier: maximumRowIdentifier)
        guard !texts.isEmpty else { rowsByText = [:]; return }
        let sortedTexts = texts.sorted()
        // Each text's column says whether the name holds it; a single text needs no column.
        let columns = sortedTexts.count == 1 ? "" : sortedTexts.map { _ in ", \(Self.condition)" }.joined()
        let patterns = sortedTexts.map(Self.pattern(holding:))
        let condition = sortedTexts.map { _ in Self.condition }.joined(separator: " OR ")
        let rows = try Row.fetchCursor(database, sql: "SELECT rowid\(columns) FROM files WHERE \(condition)",
                                       arguments: StatementArguments(sortedTexts.count == 1 ? patterns : patterns + patterns))
        var foundRows = Array(repeating: emptySet, count: sortedTexts.count)
        var foundCounts = Array(repeating: 0, count: sortedTexts.count)
        while let row = try rows.next() {
            let rowIdentifier: Int64 = row[0]
            for textIndex in sortedTexts.indices where sortedTexts.count == 1 || row[textIndex + 1] {
                foundRows[textIndex].insert(rowIdentifier)
                foundCounts[textIndex] += 1
                if foundCounts[textIndex] == Self.maximumListedRows + 1, foundCounts.allSatisfy({ count in count > Self.maximumListedRows }) { return nil }
            }
        }
        rowsByText = Dictionary(uniqueKeysWithValues: zip(sortedTexts, foundRows))
    }

    /// The rows whose name holds `text`, one of the texts the names were read for.
    func rows(holding text: String) -> SearchRowSet {
        guard let rows = rowsByText[text] else { preconditionFailure("The names were not read for this text.") }
        return rows
    }

    /// The first `limit` files whose name holds every one of `texts`: notes before attachments, then the shorter names.
    /// - Parameter names: What was read of the names for the same search, which may spare reading them again.
    static func leadingFiles(holdingEvery texts: [String], names: SearchedNames?, limit: Int, in database: Database) throws -> [LeadingFile] {
        guard !texts.isEmpty else { return [] }
        let candidateCondition: String
        let arguments: StatementArguments
        if let rowIdentifiers = try listedRows(holdingEvery: texts, names: names, in: database) {
            guard !rowIdentifiers.isEmpty else { return [] }
            candidateCondition = "rowid IN (\(databaseQuestionMarks(count: rowIdentifiers.count)))"
            arguments = StatementArguments(rowIdentifiers)
        } else {
            // Most of the vault can match a common word. Its first names come from the index on names,
            // and then every file with one of those names, as many can share a name such as `README.md`.
            let leadingNames = try String.fetchAll(database, sql: """
                SELECT folded_name FROM files WHERE \(condition(holdingEvery: texts))
                ORDER BY \(notesFirst(on: "folded_name")), length(folded_name), folded_name LIMIT ?
                """, arguments: StatementArguments(texts.map(pattern(holding:))) + [limit])
            candidateCondition = "folded_name IN (\(databaseQuestionMarks(count: leadingNames.count)))"
            arguments = StatementArguments(leadingNames)
        }
        return try Row.fetchAll(database, sql: "SELECT rowid, path, title FROM files WHERE \(candidateCondition) ORDER BY \(leadingOrder) LIMIT ?",
                                arguments: arguments + [limit])
            .map { row in LeadingFile(rowIdentifier: row["rowid"], path: row["path"], title: row["title"]) }
    }

    /// The rows whose name holds every one of `texts`, or nil when there are too many to give to SQLite one by one.
    private static func listedRows(holdingEvery texts: [String], names: SearchedNames?, in database: Database) throws -> [Int64]? {
        let knownRows = texts.compactMap { text in names?.rowsByText[text] }
        if let firstRows = knownRows.first, knownRows.count == texts.count {
            let rows = knownRows.dropFirst().reduce(into: firstRows) { rows, otherRows in rows.formIntersection(otherRows) }
            return rows.count > maximumListedRows ? nil : rows.rowIdentifiers
        }
        let rowIdentifiers = try Int64.fetchAll(database, sql: "SELECT rowid FROM files WHERE \(condition(holdingEvery: texts)) LIMIT ?",
                                                arguments: StatementArguments(texts.map(pattern(holding:))) + [maximumListedRows + 1])
        return rowIdentifiers.count > maximumListedRows ? nil : rowIdentifiers
    }

    private static let condition = "folded_name LIKE ? ESCAPE '\\'"

    private static func condition(holdingEvery texts: [String]) -> String {
        texts.map { _ in condition }.joined(separator: " AND ")
    }

    private static func pattern(holding text: String) -> String {
        "%" + VaultIndex.escapedForLike(text) + "%"
    }

    /// The kinds of file Graphite writes, which lead the pictures and documents a search or the quick switcher finds.
    static let noteExtensions: Set<String> = ["md", "canvas", "base"]

    /// An SQL value that is 0 for a note and 1 for another file.
    static func notesFirst(on column: String) -> String {
        "CASE WHEN \(column) LIKE '%.md' OR \(column) LIKE '%.canvas' OR \(column) LIKE '%.base' THEN 0 ELSE 1 END"
    }

    /// Whether `notesFirst` puts a file of this name first.
    static func isNote(fileName: String) -> Bool {
        noteExtensions.contains { noteExtension in fileName.lowercased().hasSuffix("." + noteExtension) }
    }
}
