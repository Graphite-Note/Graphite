/**
 * File: ComposedTextSearch.swift
 * ------------------------------
 * Layer: Index
 * Description: The text of the files that write Korean, Japanese, Cyrillic or Greek marks as characters of their own, in the
 *              usual spelling, for the words search looks for as text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// Korean, Japanese and the like are looked for inside words, as text (`SearchTextTokens.literalFragments`), which the
/// full-text tables cannot answer. `composed_texts` holds the text of the few files that write marks apart once more, with
/// each made part of its letter (`SearchTextTokens.composingSeparateMarks`). A vault without such files has an empty table.
/// Matches are placed in the text as written, which `search` holds.
enum ComposedTextSearch {
    static let table = "composed_texts"

    /// Makes the table and fills it, and `ScriptsWrittenTogetherSearch.table`, from the text `search` holds, so that no file
    /// is read again. Every text is read once, to see whether it writes such marks.
    static func registerMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("composed-texts-29") { database in
            try database.execute(sql: "CREATE TABLE \(table) (rowid INTEGER PRIMARY KEY, body TEXT NOT NULL)")
            var fileIdentifiers: [Int64] = []
            let texts = try Row.fetchCursor(database, sql: "SELECT rowid, path, body FROM search")
            while let row = try texts.next() {
                let path: String = row["path"] ?? "", body: String = row["body"] ?? ""
                if SearchTextTokens.composingSeparateMarks(in: path) != nil || SearchTextTokens.composingSeparateMarks(in: body) != nil {
                    fileIdentifiers.append(row["rowid"])
                }
            }
            let textOfFile = try database.cachedStatement(sql: "SELECT path, body FROM search WHERE rowid = ?")
            let wordDeletion = try database.cachedStatement(sql: "DELETE FROM \(ScriptsWrittenTogetherSearch.table) WHERE rowid = ?")
            let wordInsertion = try database.cachedStatement(sql: "INSERT INTO \(ScriptsWrittenTogetherSearch.table)(rowid, path, body) VALUES (?, ?, ?)")
            let textInsertion = try database.cachedStatement(sql: "INSERT INTO \(table)(rowid, body) VALUES (?, ?)")
            for fileIdentifier in fileIdentifiers {
                guard let row = try Row.fetchOne(textOfFile, arguments: [fileIdentifier]) else { continue }
                let path = ScriptsWrittenTogetherSearch.words(of: row["path"] ?? ""), body = ScriptsWrittenTogetherSearch.words(of: row["body"] ?? "")
                try wordDeletion.execute(arguments: [fileIdentifier])
                try wordInsertion.execute(arguments: [fileIdentifier, path.words, body.words])
                if let composed = body.composed { try textInsertion.execute(arguments: [fileIdentifier, composed]) }
            }
        }
    }

    /// Writes the composed text of a file that `files` has and this table does not.
    static func insert(_ composedBody: String, ofFileAt path: String, in database: Database) throws {
        try database.cachedStatement(sql: "INSERT INTO \(table)(rowid, body) SELECT rowid, ? FROM files WHERE path = ?")
            .execute(arguments: [composedBody, path])
    }

    /// To be called while the file still has its row in `files`.
    static func delete(ofFileAt path: String, in database: Database) throws {
        try database.cachedStatement(sql: "DELETE FROM \(table) WHERE rowid = (SELECT rowid FROM files WHERE path = ?)").execute(arguments: [path])
    }
}
