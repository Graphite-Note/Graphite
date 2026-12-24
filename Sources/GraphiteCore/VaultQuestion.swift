/**
 * File: VaultQuestion.swift
 * -------------------------
 * Layer: Core
 * Description: The words of a question put to a vault, in the form its notes are searched for them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// A question as the search for its passages reads it. Words are cut short of their endings, by a rule that holds for any
/// language, so "approves" finds "approval"; how rare a word is in the vault decides later how much it counts, so there is no
/// list of words to leave out.
public struct VaultQuestion: Equatable, Sendable {
    public struct Term: Equatable, Hashable, Sendable {
        public enum Match: Equatable, Hashable, Sendable {
            /// The start of a word.
            case wordStart
            /// Anywhere in the text: scripts written without spaces.
            case insideText
            /// Words after one another, as a date in a note's name.
            case phrase
        }

        /// Folded as `VaultQuestion.folded(_:)` does.
        public let text: String
        public let match: Match
        /// 1 for the question's own words, less for those that only might be meant.
        public let weight: Double
    }

    /// What a word added by a rewording counts beside a word of the question.
    static let addedWordWeight = 0.5
    /// A date is asked for exactly, and names few notes.
    static let dateWeight = 2.0

    /// The question as the person put it.
    public let text: String
    /// The days the question names.
    public let days: [QuestionDay]
    /// The words to look for, each once.
    public let terms: [Term]

    /// - Parameter rewordings: Other words for the question, synonyms or translations, which count less than its own.
    public init(_ text: String, days: [QuestionDay] = [], rewordings: [String] = []) {
        self.text = text
        self.days = days
        var foundTexts: Set<String> = []
        var terms: [Term] = []
        for date in days.flatMap(\.possibleDates) where foundTexts.insert(date).inserted {
            terms.append(Term(text: date, match: .phrase, weight: Self.dateWeight))
        }
        for (wording, weight) in [(text, 1)] + rewordings.map({ rewording in (rewording, Self.addedWordWeight) }) {
            for word in Self.words(in: wording) {
                let searchedText = Self.searchedForm(of: word)
                guard foundTexts.insert(searchedText).inserted else { continue }
                let match: Term.Match = SearchTextTokens.containsLettersMatchedInsideWords(word) ? .insideText : .wordStart
                terms.append(Term(text: searchedText, match: match, weight: weight))
            }
        }
        self.terms = terms
    }

    /// Without case, accents and character widths, as the full-text index reads words.
    public static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// The folded words of `text`, found by the system's rules for each language, which also part Chinese, Japanese and Thai.
    public static func words(in text: String) -> [String] {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
            guard let word else { return }
            words += folded(word).split { character in !(character.isLetter || character.isNumber) }.map(String.init)
        }
        return words
    }

    /// The part of a folded word that its other forms share. A number keeps all its digits, and a word of a script written
    /// without spaces all its characters.
    static func searchedForm(of word: String) -> String {
        guard word.contains(where: \.isLetter), !SearchTextTokens.containsLettersMatchedInsideWords(word) else { return word }
        switch word.count {
        case ..<4: return word
        case 4...5: return String(word.dropLast(1))
        case 6...8: return String(word.dropLast(2))
        default: return String(word.dropLast(3))
        }
    }
}

/// A day a question names, as "December 15th".
public struct QuestionDay: Equatable, Sendable {
    /// The words of the question that name it.
    public let words: String
    /// The dates it can mean, written as in the names of daily notes (2026-12-15), the likeliest first.
    public let possibleDates: [String]

    public init(words: String, possibleDates: [String]) {
        self.words = words
        self.possibleDates = possibleDates
    }

    /// The days `question` names. A day without a year that is still to come this year is looked for in the last year too: a
    /// question to one's own notes is more often about what was.
    public static func days(in question: String, now: Date, calendar: Calendar) -> [QuestionDay] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] } // Never nil for a date.
        let source = question as NSString
        return detector.matches(in: question, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard let date = match.date else { return nil }
            let words = source.substring(with: match.range)
            let writtenYear = String(calendar.component(.year, from: date))
            var dates = [date]
            if date > now, !words.contains(writtenYear), let yearBefore = calendar.date(byAdding: .year, value: -1, to: date) {
                dates.insert(yearBefore, at: 0)
            }
            return QuestionDay(words: words, possibleDates: dates.map { possibleDate in written(possibleDate, calendar: calendar) })
        }
    }

    /// `date` as 2026-12-15.
    public static func written(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
    }
}
