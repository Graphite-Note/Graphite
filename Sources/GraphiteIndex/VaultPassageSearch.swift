/**
 * File: VaultPassageSearch.swift
 * ------------------------------
 * Layer: Index
 * Description: The passages of a vault's notes that a question may be answered from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Notes read for one question. The full-text index ranks whole notes first, and only the best are cut into passages.
    static let maximumNotesPerQuestion = 60
    /// Notes read for one word of a script written without spaces, which the full-text index does not rank.
    static let maximumNotesPerWordWithoutSpaces = 30
    /// The start of a note that is read, in characters: a file longer than a book is not taken into memory for a question.
    static let maximumCharactersReadPerNote = 400_000
    /// Notes looked at, and characters of each, to tell the vault's languages.
    private static let languageSampleNoteCount = 60
    private static let languageSampleLength = 400

    /// The vault's notes, as answering a question reads them.
    public nonisolated var answerNotes: AnswerNotes {
        AnswerNotes(passages: { question, limit in try await self.passages(for: question, limit: limit) },
                    languageSample: { try await self.languageSample() })
    }

    /// The passages that most likely answer `question`, from the notes as the index last read them.
    nonisolated func passages(for question: VaultQuestion, limit: Int) async throws -> AnswerNotes.Found {
        try await readOnAReader { database in
            let totalNoteCount = try Int.fetchOne(database, sql: "SELECT count(*) FROM files WHERE \(Self.isReadNote)") ?? 0
            var countedTerms: [PassageRanking.CountedTerm] = []
            var missingWords: Set<String> = []
            for term in question.terms {
                try Task.checkCancellation()
                let noteCount = try Self.noteCount(of: term, in: database)
                guard noteCount > 0 else {
                    missingWords.insert(term.text)
                    continue
                }
                countedTerms.append(PassageRanking.CountedTerm(term, noteCount: noteCount, totalNoteCount: totalNoteCount))
            }
            let ranking = PassageRanking(terms: countedTerms)
            var passages: [NotePassage] = []
            for rowIdentifier in try Self.rowsOfNotes(holding: ranking.terms, in: database) {
                try Task.checkCancellation()
                passages += try Self.passages(ofNoteInRow: rowIdentifier, in: database)
            }
            return AnswerNotes.Found(passages: ranking.best(limit, of: passages), missingWords: missingWords)
        }
    }

    /// The beginnings of notes from all over the vault, to tell which languages it is written in.
    nonisolated func languageSample() async throws -> [String] {
        try await readOnAReader { database in
            let count = try Int.fetchOne(database, sql: "SELECT count(*) FROM files WHERE \(Self.isReadNote)") ?? 0
            let step = max(count / Self.languageSampleNoteCount, 1)
            return try String.fetchAll(database, sql: """
                SELECT substr(body, 1, ?) FROM search
                WHERE rowid IN (SELECT rowid FROM files WHERE \(Self.isReadNote) AND rowid % ? = 0 LIMIT ?)
                """, arguments: [Self.languageSampleLength, step, Self.languageSampleNoteCount])
        }
    }

    /// Notes whose text the index holds. PDFs, canvases and drawings are left out.
    private static let isReadNote = "contentIndexed = \(IndexedContentState.indexed.rawValue) AND basename LIKE '%.md'"

    private static func noteCount(of term: VaultQuestion.Term, in database: Database) throws -> Int {
        switch term.match {
        case .insideText:
            try Int.fetchOne(database, sql: "SELECT count(*) FROM search WHERE instr(body, ?) > 0 OR instr(path, ?) > 0",
                             arguments: [term.text, term.text]) ?? 0
        case .wordStart, .phrase:
            try Int.fetchOne(database, sql: "SELECT count(*) FROM (\(ScriptsWrittenTogetherSearch.rowsOfWords))",
                             arguments: [fullTextQuery(for: term), fullTextQuery(for: term)]) ?? 0
        }
    }

    /// The best notes for the terms: ranked by the full-text index, then those with the words it cannot find.
    private static func rowsOfNotes(holding terms: [PassageRanking.CountedTerm], in database: Database) throws -> [Int64] {
        var rows: [Int64] = []
        let isNote = "rowid IN (SELECT rowid FROM files WHERE \(isReadNote))"
        let rankedQueries = terms.filter { counted in counted.term.match != .insideText }.map { counted in fullTextQuery(for: counted.term) }
        if !rankedQueries.isEmpty {
            for table in ["search", ScriptsWrittenTogetherSearch.table] {
                rows += try Int64.fetchAll(database, sql: "SELECT rowid FROM \(table) WHERE \(table) MATCH ? AND \(isNote) ORDER BY rank LIMIT ?",
                                           arguments: [rankedQueries.joined(separator: " OR "), maximumNotesPerQuestion])
            }
        }
        for counted in terms where counted.term.match == .insideText {
            rows += try Int64.fetchAll(database, sql: "SELECT rowid FROM search WHERE (instr(body, ?) > 0 OR instr(path, ?) > 0) AND \(isNote) LIMIT ?",
                                       arguments: [counted.term.text, counted.term.text, maximumNotesPerWordWithoutSpaces])
        }
        var seenRows: Set<Int64> = []
        return rows.filter { row in seenRows.insert(row).inserted }
    }

    private static func passages(ofNoteInRow rowIdentifier: Int64, in database: Database) throws -> [NotePassage] {
        guard let row = try Row.fetchOne(database, sql: "SELECT path, substr(body, 1, ?) AS body FROM search WHERE rowid = ?",
                                         arguments: [maximumCharactersReadPerNote, rowIdentifier]) else { return [] }
        return NotePassages.passages(ofNote: row["body"] ?? "", at: try VaultPath(row["path"]))
    }

    /// What FTS5 looks for. The text is folded letters and digits, with the hyphens of a date, so its quotes close.
    private static func fullTextQuery(for term: VaultQuestion.Term) -> String {
        "\"\(term.text)\"" + (term.match == .wordStart ? "*" : "")
    }
}
