/**
 * File: VaultIndexNewestFiles.swift
 * ---------------------------------
 * Layer: Index
 * Description: The vault's files of some extensions, newest first, one page after another: what a chooser of pictures
 *              shows before anything is typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// The indexed files with one of `fileExtensions` (lowercase, without the dot) by the time they last changed, newest
    /// first and files of one time by their path, at most `limit` of those after `end`.
    ///
    /// The table has no index on that time: a page reads the paths of the whole vault, 14 ms at most among 30,000 files of
    /// which 6,000 are pictures (`NewestFilesQueryTimingTests`), and one more index would slow every scan's writing.
    public nonisolated func newestFiles(withExtensions fileExtensions: Set<String>, after end: NewestFilesPage.End? = nil,
                                        limit: Int) async throws -> NewestFilesPage {
        guard limit > 0, !fileExtensions.isEmpty else { return NewestFilesPage(files: [], end: nil) }
        let extensionCondition = Self.fileExtensionCondition(for: fileExtensions)
        var arguments = StatementArguments(extensionCondition.arguments)
        var laterFiles = ""
        if let end {
            laterFiles = " AND (modified < ? OR (modified = ? AND path > ?))"
            arguments += [end.modified, end.modified, end.path]
        }
        arguments += [limit + 1] // One more tells whether a page follows.
        let sql = "SELECT path, modified FROM files WHERE 1" + extensionCondition.sql + laterFiles + " ORDER BY modified DESC, path LIMIT ?"
        return try await readOnAReader { [arguments] database in
            let rows = try Row.fetchAll(database.cachedStatement(sql: sql), arguments: arguments)
            let shownRows = rows.prefix(limit)
            let pageEnd = rows.count > limit ? shownRows.last.map { row in NewestFilesPage.End(modified: row["modified"], path: row["path"]) } : nil
            let files = shownRows.compactMap { row in try? VaultPath(row["path"] as String) } // A stored path no vault can hold is left out.
            return NewestFilesPage(files: files, end: pageEnd)
        }
    }
}
