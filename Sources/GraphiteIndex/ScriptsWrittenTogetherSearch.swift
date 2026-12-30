/**
 * File: ScriptsWrittenTogetherSearch.swift
 * ----------------------------------------
 * Layer: Index
 * Description: The words of notes that write Latin words or numbers against Chinese, Japanese, Korean, Thai and the like, as
 *              in 我用Python写程序, set apart so that search finds them, and those of notes that write marks as characters of
 *              their own, in their usual spelling.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// `unicode61` reads letters of two scripts written together as one word, so the full-text table does not find the second.
/// `mixed_script_search` holds those files' words once more, set apart (`WordsOfTwoScripts`) or with their marks made part of
/// their letters (`SearchTextTokens.composingSeparateMarks`), and a search for words asks both tables. It keeps no text: what
/// a note says, and where, comes from `search` as for any note. A vault without such files has an empty table.
enum ScriptsWrittenTogetherSearch {
    static let table = "mixed_script_search"
    /// The rows of the files whose words match a `MATCH` query, which is given once for each of the two tables.
    /// A file may be there twice.
    static let rowsOfWords = "SELECT rowid FROM search WHERE search MATCH ? UNION ALL SELECT rowid FROM \(table) WHERE \(table) MATCH ?"

    /// Makes the table and fills it from the words and the texts `search` holds, so that no file is read again. The words are
    /// looked through first (0.7 seconds for 20,000 notes of English), and only the texts with one written so are read.
    static func registerMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("words-of-two-scripts-23") { database in
            try database.execute(sql: """
                CREATE VIRTUAL TABLE \(table) USING fts5(path, body, content='', contentless_delete=1, tokenize='unicode61 remove_diacritics 2');
                CREATE VIRTUAL TABLE temp.search_words USING fts5vocab(main, search, row);
                """)
            let words = try String.fetchAll(database, sql: "SELECT term FROM temp.search_words WHERE term GLOB '*[^\u{1}-\u{DFF}]*'")
                .filter { word in WordsOfTwoScripts.setApart(in: word) != nil }
            try database.execute(sql: "DROP TABLE temp.search_words")
            let fileIdentifiers = try identifiersOfFiles(withAnyOf: words, in: database)
            let textOfFile = try database.cachedStatement(sql: "SELECT path, body FROM search WHERE rowid = ?")
            let insertion = try database.cachedStatement(sql: "INSERT INTO \(table)(rowid, path, body) VALUES (?, ?, ?)")
            for fileIdentifier in fileIdentifiers.sorted() {
                guard let row = try Row.fetchOne(textOfFile, arguments: [fileIdentifier]) else { continue }
                let path = setApart(row["path"]), body = setApart(row["body"])
                guard !path.isEmpty || !body.isEmpty else { continue }
                try insertion.execute(arguments: [fileIdentifier, path, body])
            }
        }
    }

    /// The files to look into for `words`: every file when there are so many words, as in a vault of Chinese notes, that asking
    /// for one after the other takes longer than reading the texts.
    private static func identifiersOfFiles(withAnyOf words: [String], in database: Database) throws -> Set<Int64> {
        let fileCount = try Int.fetchOne(database, sql: "SELECT count(*) FROM files") ?? 0
        guard words.count < fileCount else { return try Int64.fetchSet(database, sql: "SELECT rowid FROM files") }
        let filesWithWord = try database.cachedStatement(sql: "SELECT rowid FROM search WHERE search MATCH ?")
        var fileIdentifiers: Set<Int64> = []
        for word in words { fileIdentifiers.formUnion(try Int64.fetchAll(filesWithWord, arguments: ["\"\(word)\""])) }
        return fileIdentifiers
    }

    /// Writes the words of a file that `files` has, in place of those it had. Most files have none.
    static func replaceWords(ofFileAt path: VaultPath, with words: (path: String, body: String), composedBody: String?,
                             in database: Database) throws {
        try deleteWords(ofFileAt: path.rawValue, in: database)
        if let composedBody { try ComposedTextSearch.insert(composedBody, ofFileAt: path.rawValue, in: database) }
        guard !words.path.isEmpty || !words.body.isEmpty else { return }
        try database.cachedStatement(sql: "INSERT INTO \(table)(rowid, path, body) SELECT rowid, ?, ? FROM files WHERE path = ?")
            .execute(arguments: [words.path, words.body, path.rawValue])
    }

    /// To be called while the file still has its row in `files`.
    static func deleteWords(ofFileAt path: String, in database: Database) throws {
        try database.cachedStatement(sql: "DELETE FROM \(table) WHERE rowid = (SELECT rowid FROM files WHERE path = ?)").execute(arguments: [path])
        try ComposedTextSearch.delete(ofFileAt: path, in: database)
    }

    /// The words of `text` set apart, or no text when none is written in two scripts.
    static func setApart(_ text: String?) -> String {
        text.flatMap(WordsOfTwoScripts.setApart(in:)) ?? ""
    }

    /// What this table holds of a file's path or text: its words set apart, and, where marks are written as characters of
    /// their own, the words with them made part of their letters. `composed` is the text so made.
    static func words(of text: String) -> (words: String, composed: String?) {
        guard let composed = SearchTextTokens.composingSeparateMarks(in: text) else { return (setApart(text), nil) }
        return (WordsOfTwoScripts.setApart(in: composed) ?? composed, composed)
    }

    /// The files whose words match `phrase`, an FTS5 phrase as `search` takes it, as a condition on `files`.
    static func condition(phrase: String, onlyInBody: Bool) -> SearchSQLCondition {
        let query = (onlyInBody ? "body : " : "") + phrase
        return SearchSQLCondition(sql: "files.rowid IN (SELECT rowid FROM search WHERE search MATCH ?) "
                                      + "OR files.rowid IN (SELECT rowid FROM \(table) WHERE \(table) MATCH ?)",
                                  arguments: [query, query], isExact: true)
    }
}
