/**
 * File: PassageRanking.swift
 * --------------------------
 * Layer: Core
 * Description: Which passages of the notes found most likely answer a question.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// Ranks passages by BM25: a passage counts for each word of the question it holds, more for a word few notes have, and less
/// for each further time it holds it. The note's name, its folders and the headings around the passage count too, for a line
/// such as "73 minutes" says what it is about only there.
public struct PassageRanking: Sendable {
    /// A word of the question that the vault has.
    public struct CountedTerm: Equatable, Sendable {
        public let term: VaultQuestion.Term
        /// How much the word tells passages apart.
        public let weight: Double

        /// - Parameter noteCount: How many of the vault's `totalNoteCount` notes have it.
        public init(_ term: VaultQuestion.Term, noteCount: Int, totalNoteCount: Int) {
            self.term = term
            let without = Double(max(totalNoteCount - noteCount, 0)) + 0.5
            weight = term.weight * log(1 + without / (Double(noteCount) + 0.5))
        }
    }

    /// Words that count less than this part of the strongest one say nothing about a passage, as "the" does.
    static let minimumShareOfStrongestWeight = 0.12
    /// How much a word in the note's name or in a heading counts beside one in the passage.
    static let surroundingsShare = 0.8
    /// BM25's saturation of a repeated word, and the length of an ordinary passage in words.
    static let repetitionSaturation = 1.2
    static let ordinaryWordCount = 90.0
    /// The part of the saturation that grows with the passage's length.
    static let lengthShare = 0.6

    public let terms: [CountedTerm]

    public init(terms: [CountedTerm]) {
        let strongestWeight = terms.map(\.weight).max() ?? 0
        self.terms = terms.filter { counted in counted.weight >= strongestWeight * Self.minimumShareOfStrongestWeight }
    }

    /// The passages that hold any of the words, best first and no more than `limit`.
    public func best(_ limit: Int, of passages: [NotePassage]) -> [NotePassage] {
        let ranked = passages.map { passage in Ranked(passage: passage, score: score(of: passage)) }.filter { ranked in ranked.score > 0 }
        return ranked.sorted { first, second in first.stands(before: second) }.prefix(limit).map(\.passage)
    }

    private struct Ranked {
        let passage: NotePassage
        let score: Double

        /// Equal scores follow the path, so the same question gives the same passages.
        func stands(before other: Ranked) -> Bool {
            score == other.score ? passage.path.rawValue < other.passage.path.rawValue : score > other.score
        }
    }

    func score(of passage: NotePassage) -> Double {
        let text = SearchedText(passage.text)
        let surroundings = SearchedText(([passage.path.rawValue] + passage.headings).joined(separator: " "))
        let relativeLength = Double(text.words.count) / Self.ordinaryWordCount
        let saturation = Self.repetitionSaturation * (1 - Self.lengthShare + Self.lengthShare * relativeLength)
        var score = 0.0
        for counted in terms {
            var count = Double(text.count(of: counted.term))
            if surroundings.count(of: counted.term) > 0 { count += Self.surroundingsShare }
            guard count > 0 else { continue }
            score += counted.weight * count * (1 + Self.repetitionSaturation) / (count + saturation)
        }
        return score
    }

    /// Folded text and its words, read once for all the terms.
    private struct SearchedText {
        let folded: String
        let words: [String]

        init(_ text: String) {
            folded = VaultQuestion.folded(text)
            words = VaultQuestion.words(in: text)
        }

        func count(of term: VaultQuestion.Term) -> Int {
            switch term.match {
            case .wordStart: words.count { word in word.hasPrefix(term.text) }
            case .insideText, .phrase: folded.components(separatedBy: term.text).count - 1
            }
        }
    }
}
