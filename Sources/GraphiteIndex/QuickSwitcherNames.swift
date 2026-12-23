/**
 * File: QuickSwitcherNames.swift
 * ------------------------------
 * Layer: Index
 * Description: The files whose names may match what is typed in the quick switcher, from the index on names.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GRDB

/// The files whose names may match what is typed in the quick switcher, read from `files_folded_name`,
/// which has nothing but the names. Which of them reach the ranking goes by how well the name matches and
/// how little else it holds, not by how deep the file is: an exact name in a deep folder is never dropped
/// for weak matches with short paths. Notes come before other files, as in the ranking, so thousands of pictures with
/// short names never take the place of the notes that match as well.
struct QuickSwitcherNames {
    private let foldedQuery: String
    private let candidatePattern: FuzzyCandidatePattern
    /// Keeps the names with one of the extensions asked for; empty without a limit on them.
    private let extensionCondition: String
    private let extensionPatterns: [String]
    /// False when the extensions asked for leave out every kind of note.
    private let mayFindNotes: Bool

    init(query: String, candidatePattern: FuzzyCandidatePattern, fileExtensions: Set<String>?) {
        foldedQuery = VaultIndex.foldedKey(query)
        self.candidatePattern = candidatePattern
        let sortedExtensions = (fileExtensions ?? []).sorted()
        extensionPatterns = sortedExtensions.map { fileExtension in "%." + VaultIndex.escapedForLike(VaultIndex.foldedKey(fileExtension)) }
        let conditions = sortedExtensions.map { _ in "folded_name LIKE ? ESCAPE '\\'" }.joined(separator: " OR ")
        extensionCondition = sortedExtensions.isEmpty ? "" : " AND (\(conditions))"
        mayFindNotes = sortedExtensions.isEmpty || !SearchedNames.noteExtensions.isDisjoint(with: sortedExtensions)
    }

    /// Up to `limit` files, with the columns `path` and `basename`, in no particular order.
    func rows(limit: Int, in database: Database) throws -> [Row] {
        // Notes whose names start with the query come before all others, and the index has them side by side. A letter
        // or two starts more of them than are ranked, and then the others need no reading.
        let namesStartingWithTheQuery = try rows(where: "folded_name >= ? AND folded_name < ?", arguments: startBounds,
                                                 order: exactNameFirst, limit: limit, in: database)
        if namesStartingWithTheQuery.count == limit, let lastName = namesStartingWithTheQuery.last,
           !mayFindNotes || SearchedNames.isNote(fileName: lastName["basename"]) { return namesStartingWithTheQuery }
        let containsTheQuery = "%" + VaultIndex.escapedForLike(foldedQuery) + "%"
        // A note that holds the query in a row, another file that does, then the letters scattered: `SwitcherCandidate.tier`.
        let closeness = (sql: "CASE WHEN folded_name >= ? AND folded_name < ? THEN 0 WHEN folded_name LIKE ? ESCAPE '\\' THEN 1 ELSE 4 END + 2 * "
                            + SearchedNames.notesFirst(on: "folded_name"),
                         arguments: startBounds + [containsTheQuery])
        return try rows(where: candidatePattern.sql(on: "folded_name"), arguments: candidatePattern.arguments, order: closeness, limit: limit, in: database)
    }

    /// The first text starting with the query, and the first after all of those.
    private var startBounds: [String] { [foldedQuery, foldedQuery + "\u{10FFFF}"] }

    /// The name equal to the query first, with or without an extension, then the notes.
    private var exactNameFirst: (sql: String, arguments: [String]) {
        // `/` is the character after `.`, and no name holds it.
        ("CASE WHEN folded_name = ? OR (folded_name >= ? AND folded_name < ?) THEN 0 ELSE 1 END, "
            + SearchedNames.notesFirst(on: "folded_name"), [foldedQuery, foldedQuery + ".", foldedQuery + "/"])
    }

    private func rows(where condition: String, arguments: [String], order: (sql: String, arguments: [String]), limit: Int,
                      in database: Database) throws -> [Row] {
        // The order is settled on the names alone, and only the files kept are looked up in the table.
        try Row.fetchAll(database, sql: """
            SELECT files.path, files.basename FROM (
                SELECT rowid AS rowIdentifier FROM files WHERE \(condition)\(extensionCondition) ORDER BY \(order.sql), length(folded_name), folded_name LIMIT ?
            ) CROSS JOIN files ON files.rowid = rowIdentifier
            """, arguments: StatementArguments(arguments + extensionPatterns + order.arguments) + [limit])
    }
}
