/**
 * File: PassageExcerpt.swift
 * --------------------------
 * Layer: Core
 * Description: The one line or sentence of a passage that says most about a question, to show or read out with an answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

extension NotePassage {
    /// Lines longer than this are looked at sentence by sentence, in UTF-16 units.
    private static let longestWholeLine = 200

    /// The line of the passage, or the sentence of a long line, with the most words of `text` (a question, and its answer when
    /// there is one), read without its Markdown. The first of equals.
    public func readableExcerpt(sharingWordsWith wantedText: String) -> String {
        let words = Set(VaultQuestion(wantedText).terms.map(\.text))
        let best = pieces.map { piece in
            (piece: piece, sharedCount: Set(VaultQuestion.words(in: piece).map(VaultQuestion.searchedForm)).intersection(words).count)
        }.reduce(nil as (piece: String, sharedCount: Int)?) { best, candidate in
            guard let best, best.sharedCount >= candidate.sharedCount else { return candidate }
            return best
        }
        return SearchMatch(excerpt: best?.piece ?? text, highlightedRanges: [], location: 0, length: 0).readableExcerpt().excerpt
    }

    private var pieces: [String] {
        text.split(whereSeparator: \.isNewline).map(String.init).flatMap { line -> [String] in
            guard line.utf16.count > Self.longestWholeLine else { return [line] }
            return line.sentences.map { sentence in sentence.trimmingCharacters(in: .whitespaces) }
        }
        // A table's delimiter row, a rule or a fence says nothing.
        .filter { piece in piece.contains { character in character.isLetter || character.isNumber } }
    }
}
