/**
 * File: MomentDateReader.swift
 * ----------------------------
 * Layer: Core
 * Description: Reads the day a text names in a Moment date format, with the format prepared once for many texts.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 02/11/2026
 */

import Foundation

/// A Moment date format prepared to read many texts, as the file names of a daily notes folder:
/// the format is split and its pattern compiled once, not for each name.
public struct MomentDateReader: Sendable {
    private let expression: NSRegularExpression
    private let fields: [String]
    /// For each token that is a name: what each written form means, as a month, weekday index or day. A form two
    /// languages use for different things keeps both meanings, and a month written so names no day.
    private let namesByToken: [String: [String: [Int]]]
    private let languages: [MomentDateLanguage]
    private let readsOnlyEnglish: Bool
    private let westernForms: [Character: Character]

    /// Whether the format holds a name in a language, so that a name may read as the same day in another form.
    public var readsNames: Bool { !namesByToken.isEmpty }

    /// nil when the format has a token that names no part of a day to read (hours, for one),
    /// or makes no valid pattern.
    /// - Parameter languages: The languages names are read in, the first winning where two share a form.
    public init?(format: String, languages: [MomentDateLanguage] = [.english]) {
        let readsOnlyEnglish = languages.allSatisfy { language in language == .english }
        let westernForms: [Character: Character] = languages.reduce(into: [:]) { forms, language in
            forms.merge(language.westernFormsOfOwnDigits) { first, _ in first }
        }
        var pattern = "^"
        var fields: [String] = []
        var namesByToken: [String: [String: [Int]]] = [:]
        for piece in MomentDateFormat.pieces(of: format) {
            switch piece {
            case .literal(let literal):
                pattern += NSRegularExpression.escapedPattern(for: literal.precomposedStringWithCanonicalMapping)
            case .token(let token):
                if let names = Self.names(of: token, languages: languages, westernForms: westernForms) {
                    namesByToken[token] = names
                    let alternatives = names.keys.sorted { first, second in first.count > second.count }
                        .map { name in NSRegularExpression.escapedPattern(for: name) }
                    pattern += "(" + alternatives.joined(separator: "|") + ")"
                } else {
                    guard let numberPattern = Self.numberPattern(of: token) else { return nil }
                    pattern += numberPattern
                }
                fields.append(token)
            }
        }
        guard let expression = try? NSRegularExpression(pattern: pattern + "$", options: .caseInsensitive) else { return nil } // A malformed format: no date.
        self.expression = expression
        self.fields = fields
        self.namesByToken = namesByToken
        self.languages = languages.isEmpty ? [.english] : languages
        self.readsOnlyEnglish = readsOnlyEnglish
        self.westernForms = westernForms
    }

    private static func numberPattern(of token: String) -> String? {
        switch token {
        case "YYYY", "Y", "yyyy", "yyy", "yy", "y": "(\\d{4})" // Moment writes the whole year for each but YY.
        case "YY", "MM", "DD": "(\\d{2})"
        case "M", "D": "(\\d{1,2})"
        // These name no day by themselves; they are compared with the day the others name. Formats file notes by them: `gggg/[W]ww/YYYY-MM-DD`.
        case "gggg", "GGGG": "(\\d{4})"
        case "DDDD": "(\\d{3})"
        case "DDD": "(\\d{1,3})"
        case "ww", "WW", "gg", "GG": "(\\d{2})"
        case "w", "W": "(\\d{1,2})"
        case "Q", "E", "e", "d": "(\\d)"
        default: nil
        }
    }

    private static func names(of token: String, languages: [MomentDateLanguage], westernForms: [Character: Character]) -> [String: [Int]]? {
        let formsOfLanguage: (MomentDateLanguage) -> [[String]]
        switch token {
        case "MMMM": formsOfLanguage = { language in [language.months, language.monthsAfterDay] + language.otherMonthForms }
        case "MMM":
            formsOfLanguage = { language in
                [language.abbreviatedMonths] + language.otherAbbreviatedMonthForms + (language == .english ? [] : [language.months, language.monthsAfterDay])
            }
        case "dddd": formsOfLanguage = { language in [language.weekdays] + language.otherWeekdayForms }
        case "ddd": formsOfLanguage = { language in [language.abbreviatedWeekdays] + language.otherAbbreviatedWeekdayForms }
        case "dd": formsOfLanguage = { language in [language.shortestWeekdays] + language.otherShortestWeekdayForms }
        case "Do": formsOfLanguage = { language in [(1...31).map { day in language.ordinal(day) }] }
        default: return nil
        }
        let startsAtZero = token.hasPrefix("d")
        var names: [String: [Int]] = [:]
        func add(_ name: String, meaning: Int) {
            let key = String(normalizedName(name).map { character in westernForms[character] ?? character })
            if names[key]?.contains(meaning) != true { names[key, default: []].append(meaning) }
        }
        for language in languages {
            for forms in formsOfLanguage(language) {
                for (index, name) in forms.enumerated() where !name.isEmpty {
                    let meaning = startsAtZero ? index : index + 1
                    add(name, meaning: meaning)
                    // An abbreviation is written with its dot by one writer and without by the other.
                    if token == "MMM" || token == "ddd" {
                        if name.hasSuffix(".") { add(String(name.dropLast()), meaning: meaning) } else { add(name + ".", meaning: meaning) }
                    }
                }
            }
        }
        return names
    }

    /// One spelling for a name as it is written and as it is read: precomposed, in lower case.
    private static func normalizedName(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// The day `text` names, or nil when it is not written in the format or names a day that does not exist.
    public func date(from text: String, timeZone: TimeZone = .current) -> Date? {
        let readable = readsOnlyEnglish ? text : String(text.precomposedStringWithCanonicalMapping.map { character in
            westernForms[character] ?? character
        })
        let nsText = readable as NSString
        guard let match = expression.firstMatch(in: readable, range: NSRange(location: 0, length: nsText.length)) else { return nil }
        var components = DateComponents()
        var captures: [(token: String, text: String, nameMeanings: [Int])] = []
        for (fieldIndex, field) in fields.enumerated() {
            let captured = nsText.substring(with: match.range(at: fieldIndex + 1))
            let meanings = namesByToken[field].flatMap { names in names[Self.normalizedName(captured)] } ?? []
            captures.append((field, captured, meanings))
            switch field {
            case "YYYY", "Y", "yyyy", "yyy", "yy", "y": components.year = Int(captured)
            case "YY": components.year = Int(captured).map { twoDigits in twoDigits > 68 ? 1900 + twoDigits : 2000 + twoDigits }
            // A name that means two months names no one day, and is not guessed at.
            case "MMMM", "MMM": components.month = meanings.count == 1 ? meanings.first : nil
            case "MM", "M": components.month = Int(captured)
            case "DD", "D": components.day = Int(captured)
            case "Do": components.day = meanings.first
            default: break
            }
        }
        guard components.year != nil, components.month != nil, components.day != nil else { return nil }
        let calendar = MomentDateFormat.gregorianCalendar(timeZone: timeZone)
        guard let date = calendar.date(from: components) else { return nil }
        let everyPartFits = captures.allSatisfy { capture in
            Self.capture(capture, fits: date, calendar: calendar, timeZone: timeZone, languages: languages)
        }
        return everyPartFits ? date : nil
    }

    /// Whether a part read is what the day has: otherwise it named a day that does not exist (31 April, or a wrong weekday).
    private static func capture(_ capture: (token: String, text: String, nameMeanings: [Int]), fits date: Date, calendar: Calendar, timeZone: TimeZone,
                                languages: [MomentDateLanguage]) -> Bool {
        let dayParts = calendar.dateComponents([.month, .day, .weekday], from: date)
        switch capture.token {
        case "MMMM", "MMM": return dayParts.month.map(capture.nameMeanings.contains) ?? false
        case "dddd", "ddd", "dd": return dayParts.weekday.map { weekday in capture.nameMeanings.contains(weekday - 1) } ?? false
        case "Do": return dayParts.day.map(capture.nameMeanings.contains) ?? false
        case "w", "ww", "gg", "gggg", "e":
            // Languages number the weeks differently, and the note may have been named in any of them.
            return languages.contains { language in
                MomentDateFormat.value(of: capture.token, for: date, calendar: MomentDateFormat.gregorianCalendar(timeZone: timeZone, language: language),
                                       timeZone: timeZone, language: language, monthFollowsDay: false) == capture.text
            }
        default:
            let written = MomentDateFormat.value(of: capture.token, for: date, calendar: calendar, timeZone: timeZone, language: .english,
                                                 monthFollowsDay: false)
            return written == capture.text
        }
    }
}
