/**
 * File: VaultIndexSameContents.swift
 * ----------------------------------
 * Layer: Index
 * Description: A file whose date moved and whose contents did not has only its dates written again, not its text, links,
 *              tags, headings and properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation
import GRDB

extension VaultIndex {
    /// Finds the row of a file whose text is the one given. The size is compared too: a migration that has files read
    /// again sets it to one no file has, and the rows made from the same text are then to be written again.
    private static let sameContentsQuery = """
        SELECT 1 FROM files JOIN search ON search.rowid = files.rowid
        WHERE files.path = ? AND files.size = ? AND files.contentIndexed = ? AND search.body = ?
        """

    /// Writes a file's new dates when that is all that changed of it, and says whether it was. A sync or a tool that copies
    /// a folder over itself gives thousands of files new dates. Writing the text and every other row of each wrote about
    /// twice its size and more to the disk, and iPadOS reported Graphite for 1 GB written within two minutes of a start
    /// (2026-12-25).
    ///
    /// Everything the index holds of a note or a PDF comes from its path and its text, so the same text means the same
    /// rows. The text of a canvas or a drawing is not kept, so those are always written.
    static func writesOnlyDates(of prepared: PreparedFile, generation: String, in database: Database) throws -> Bool {
        let file = prepared.file
        guard prepared.semantics == nil || !isReadForLinksOnly(file.path) else { return false }
        let holdsSameContents = try Bool.fetchOne(database.cachedStatement(sql: sameContentsQuery), arguments: [
            file.path.rawValue, file.size, prepared.contentState.rawValue, prepared.searchableText
        ]) ?? false
        guard holdsSameContents else { return false }
        try database.cachedStatement(sql: "UPDATE files SET modified = ?, created = ?, generation = ? WHERE path = ?").execute(arguments: [
            file.modified.timeIntervalSince1970, (file.created ?? file.modified).timeIntervalSince1970, generation, file.path.rawValue
        ])
        return true
    }
}
