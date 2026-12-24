/**
 * File: VaultUnreadNotes.swift
 * ----------------------------
 * Layer: Index
 * Description: An index of only the notes whose text is not in the vault's index, so that counting or listing them does not
 *              read the row of every file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GRDB

extension VaultIndex {
    /// The condition of the index `files_unread_notes`. SQLite uses that index only for a query that repeats it as it stands.
    /// 1 is `IndexedContentState.indexed`.
    private static let isUnreadNote = "contentIndexed != 1 AND (path LIKE '%.md' OR path LIKE '%.markdown')"

    /// Asked at the end of each scan of a folder, and so for every folder a sync reports.
    static let unreadNoteCountQuery = "SELECT COUNT(*) FROM files WHERE \(isUnreadNote)"

    /// Asked each time a sync reports files. Its arguments are the content state, the largest size read and the most notes wanted.
    static let notesInTheCloudQuery = "SELECT path FROM files WHERE \(isUnreadNote) AND contentIndexed = ? AND size <= ? ORDER BY path LIMIT ?"

    /// Without it both queries read the row of every file, a third of each folder's scan in a vault of 70,000 files.
    static func registerUnreadNotesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("unread-notes-26") { database in
            try database.execute(sql: "CREATE INDEX files_unread_notes ON files(contentIndexed, path, size) WHERE \(isUnreadNote)")
        }
    }
}
