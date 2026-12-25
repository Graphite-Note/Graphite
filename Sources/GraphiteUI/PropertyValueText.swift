/**
 * File: PropertyValueText.swift
 * -----------------------------
 * Layer: UI
 * Description: The types a property is converted between, and how typed numbers and dates are read and written in
 *              Obsidian's own formats.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// The types the Properties view's "Convert Value" menu converts between.
enum PropertyValueKind: CaseIterable, Hashable {
    case text, list, number, checkbox, date, dateTime

    /// Nil for nested YAML, which has no editable type.
    init?(_ value: PropertyValue) {
        switch value {
        case .empty, .text: self = .text
        case .list: self = .list
        case .number: self = .number
        case .checkbox: self = .checkbox
        case .date: self = .date
        case .dateTime: self = .dateTime
        case .unsupported: return nil
        }
    }

    /// The field a property of the vault's `type` is given when it is added to a note.
    init(type: PropertyType) {
        switch type {
        case .text: self = .text
        case .multitext, .tags, .aliases: self = .list
        case .number: self = .number
        case .checkbox: self = .checkbox
        case .date: self = .date
        case .datetime: self = .dateTime
        }
    }

    /// Obsidian's icon for the type, as the panel draws it beside a property's name.
    var systemImage: String {
        switch self {
        case .text: "text.alignleft"
        case .list: "list.bullet"
        case .number: "number"
        case .checkbox: "checkmark.square"
        case .date: "calendar"
        case .dateTime: "clock"
        }
    }

    var title: String {
        switch self {
        case .text: "Text"
        case .list: "List"
        case .number: "Number"
        case .checkbox: "Checkbox"
        case .date: "Date"
        case .dateTime: "Date & Time"
        }
    }

    /// `value` as this type, or nil when converting would lose it (text that is not a
    /// number, a date or a checkbox state). Graphite does not write `types.json`, so the
    /// converted value is the change; it never replaces a value with a made-up one. An
    /// empty value takes a starting value (0, unchecked, today) for the user to change.
    @MainActor static func converted(_ value: PropertyValue, to kind: PropertyValueKind, now: Date = .now) -> PropertyValue? {
        if case .unsupported = value { return nil }
        let scalarText: String? = switch value {
        case .list(let items): items.count == 1 ? items[0] : (items.isEmpty ? "" : nil)
        default: value.displayText
        }
        let trimmedText = scalarText?.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .text:
            return value.displayText.isEmpty ? .empty : .text(value.displayText)
        case .list:
            if case .list = value { return value }
            return value.displayText.isEmpty ? .list([]) : .list([value.displayText])
        case .number:
            if case .number = value { return value }
            guard let trimmedText else { return nil }
            if trimmedText.isEmpty { return .number(0) }
            return PropertyNumberText.number(from: trimmedText).map(PropertyValue.number)
        case .checkbox:
            if case .checkbox = value { return value }
            switch trimmedText?.lowercased() {
            case "": return .checkbox(false)
            case "true": return .checkbox(true)
            case "false": return .checkbox(false)
            default: return nil
            }
        case .date, .dateTime:
            guard let trimmedText else { return nil }
            let includesTime = kind == .dateTime
            let date: Date
            if trimmedText.isEmpty { date = now }
            else if let parsedDate = PropertyDateText.parse(trimmedText) { date = parsedDate.date }
            else { return nil }
            let text = PropertyDateText.text(for: date, pattern: includesTime ? PropertyDateText.dateTimePattern : PropertyDateText.datePattern)
            return includesTime ? .dateTime(text) : .date(text)
        }
    }
}

/// Reads a typed number the way people write one: with a comma or a period as the
/// decimal separator, with thousands separators, and in the digits of any script. Anything
/// else is refused rather than guessed, including `nan`, `inf` and hexadecimal, which
/// `Double(_:)` accepts but YAML would read back as text.
enum PropertyNumberText {
    static func number(from text: String, locale: Locale = .current) -> Double? {
        let trimmedText = withPlainDigits(text.trimmingCharacters(in: .whitespaces))
        var body = Substring(trimmedText)
        var sign = ""
        if let first = body.first, first == "-" || first == "+" { sign = String(first); body = body.dropFirst() }
        guard let normalized = normalizedSeparators(in: withoutGroupMarks(String(body), locale: locale), commaIsDecimal: locale.decimalSeparator == ","),
              normalized.range(of: "^([0-9]+(\\.[0-9]*)?|\\.[0-9]+)([eE][-+]?[0-9]+)?$", options: .regularExpression) != nil,
              let number = Double(sign + normalized), number.isFinite else { return nil }
        return number
    }

    /// The text with every script's decimal digits as `0` to `9`, and the separators and signs typed with them as `.`,
    /// `,`, `-` and `+`: an Arabic or a Persian keyboard types `١٢٫٥`, and Japanese or Chinese input the full-width `１２．５`.
    static func withPlainDigits(_ text: String) -> String {
        guard text.utf8.contains(where: { byte in byte >= 0x80 }) else { return text }
        return String(text.map { character in
            switch character {
            case "\u{066B}", "\u{FF0E}": return "." // The Arabic decimal separator and the full-width period.
            case "\u{FF0C}": return "," // The full-width comma.
            case "\u{2212}", "\u{FF0D}": return "-" // The minus sign and the full-width hyphen.
            case "\u{FF0B}": return "+"
            default:
                guard character.unicodeScalars.count == 1, character.unicodeScalars.first?.properties.numericType == .decimal,
                      let digit = character.wholeNumberValue else { return character }
                return Character(String(digit))
            }
        })
    }

    /// The text without the marks that part its thousands and are nothing else: the Arabic separator, and spaces or
    /// apostrophes where the region writes them so, as French `1 234,5` and Swiss `1’234.5` do. In any other place, or
    /// another region, they stay, and the number is refused.
    private static func withoutGroupMarks(_ text: String, locale: Locale) -> String {
        let marks: Set<Character> = switch locale.groupingSeparator {
        case " ", "\u{00A0}", "\u{202F}": ["\u{066C}", " ", "\u{00A0}", "\u{202F}"]
        case "'", "\u{2019}": ["\u{066C}", "'", "\u{2019}"]
        default: ["\u{066C}"]
        }
        let integerPart = text.prefix { character in character.isWholeNumber || marks.contains(character) }
        let groups = integerPart.split(omittingEmptySubsequences: false) { character in marks.contains(character) }
        guard let firstGroup = groups.first, (1...3).contains(firstGroup.count), !firstGroup.hasPrefix("0"),
              groups.dropFirst().allSatisfy({ group in group.count == 3 }) else { return text }
        return groups.joined() + text[integerPart.endIndex...]
    }

    /// The text with the decimal separator as a period and no thousands separators, or
    /// nil when the separators are not in positions a number allows.
    private static func normalizedSeparators(in text: String, commaIsDecimal: Bool) -> String? {
        let commaCount = text.filter { character in character == "," }.count
        let periodCount = text.filter { character in character == "." }.count
        let decimalSeparator: Character?
        let groupingSeparator: Character?
        if commaCount > 0 && periodCount > 0 {
            // Both appear, as in `1.234,5` or `1,234.5`: the last one is the decimal separator.
            guard let lastSeparator = text.last(where: { character in character == "," || character == "." }) else { return nil }
            decimalSeparator = lastSeparator
            groupingSeparator = lastSeparator == "," ? "." : ","
        } else if commaCount + periodCount == 0 {
            return text
        } else {
            let separator: Character = commaCount > 0 ? "," : "."
            let digitsAfterSeparator = text.split(separator: separator, omittingEmptySubsequences: false).last?.count ?? 0
            // `1,000` is a thousand where the comma groups digits, and one where it is the
            // decimal separator; the device's language decides, as the keyboard does. A
            // single period is always a decimal point: numbers are shown and stored that
            // way, so editing a shown `2.125` must not read it as 2125.
            let commaGroupsDigits = separator == "," && !commaIsDecimal
            if commaCount + periodCount > 1 || (digitsAfterSeparator == 3 && commaGroupsDigits) {
                decimalSeparator = nil
                groupingSeparator = separator
            } else {
                decimalSeparator = separator
                groupingSeparator = nil
            }
        }
        var integerPart = Substring(text)
        var fractionPart: Substring?
        if let decimalSeparator {
            let parts = text.split(separator: decimalSeparator, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            integerPart = parts[0]
            fractionPart = parts[1]
            if let groupingSeparator, fractionPart?.contains(groupingSeparator) == true { return nil }
        }
        if let groupingSeparator, integerPart.contains(groupingSeparator) {
            let groups = integerPart.split(separator: groupingSeparator, omittingEmptySubsequences: false)
            guard let firstGroup = groups.first, (1...3).contains(firstGroup.count),
                  groups.dropFirst().allSatisfy({ group in group.count == 3 }) else { return nil }
            integerPart = Substring(groups.joined())
        }
        return fractionPart.map { fraction in integerPart + "." + fraction } ?? String(integerPart)
    }
}

/// Property dates in the forms Obsidian and `NoteProperties` recognize: `2026-09-23`,
/// then a `T` or a space, `14:30`, optional seconds and an optional fraction.
enum PropertyDateText {
    struct ParsedDate {
        let date: Date
        /// The `DateFormatter` pattern that writes the date back in the same form.
        let pattern: String
        var hasTime: Bool { pattern != PropertyDateText.datePattern }
    }

    /// Obsidian's stored formats: `YYYY-MM-DD` and `YYYY-MM-DDTHH:mm`.
    static let datePattern = "yyyy-MM-dd"
    static let dateTimePattern = "yyyy-MM-dd'T'HH:mm"
    private static let shapeExpression = PropertyDateTextPattern.shapeExpression.compiled()

    /// Nil for text that is not a real date in one of those forms, such as `2026-02-30`.
    @MainActor static func parse(_ text: String) -> ParsedDate? { parse(text, timeZone: .current) }

    @MainActor static func parse(_ text: String, timeZone: TimeZone) -> ParsedDate? {
        guard let pattern = pattern(for: text) else { return nil }
        let dateFormatter = formatter(pattern: pattern, timeZone: timeZone)
        // A formatter rolls `2026-02-30` over to March; only text it writes back the same
        // way is a real date.
        guard let date = dateFormatter.date(from: text), dateFormatter.string(from: date) == text else { return nil }
        return ParsedDate(date: date, pattern: pattern)
    }

    @MainActor static func text(for date: Date, pattern: String) -> String {
        formatter(pattern: pattern, timeZone: .current).string(from: date)
    }

    /// The picked day and, when the picker shows the time, its hour and minute. The rest
    /// of the time comes from `original`: a date picker never shows seconds, and a
    /// date-only picker does not show the time of a value that has one. Counted in Gregorian
    /// years whatever `personalCalendar` is: the Japanese calendar counts them within an era, and 1980 (Showa 55) put
    /// together again without the era was 2073 (Reiwa 55).
    static func combining(pickedDate: Date, original: Date, pickerShowsTime: Bool, personalCalendar: Calendar = .current) -> Date {
        let calendar = Calendar.vaultDays(following: personalCalendar)
        var components = calendar.dateComponents([.year, .month, .day], from: pickedDate)
        let originalTime = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: original)
        if pickerShowsTime {
            let pickedTime = calendar.dateComponents([.hour, .minute], from: pickedDate)
            let keepsOriginalSeconds = pickedTime.hour == originalTime.hour && pickedTime.minute == originalTime.minute
            components.hour = pickedTime.hour
            components.minute = pickedTime.minute
            components.second = keepsOriginalSeconds ? originalTime.second : 0
            components.nanosecond = keepsOriginalSeconds ? originalTime.nanosecond : 0
        } else {
            components.hour = originalTime.hour
            components.minute = originalTime.minute
            components.second = originalTime.second
            components.nanosecond = originalTime.nanosecond
        }
        return calendar.date(from: components) ?? pickedDate
    }

    private static func pattern(for text: String) -> String? {
        let textRange = NSRange(text.startIndex..., in: text)
        guard let match = shapeExpression.firstMatch(in: text, range: textRange) else { return nil }
        let separatorRange = match.range(at: 1)
        guard separatorRange.location != NSNotFound else { return datePattern }
        let separator = (text as NSString).substring(with: separatorRange) == "T" ? "'T'" : " "
        var pattern = "yyyy-MM-dd" + separator + "HH:mm"
        // `yyyy-MM-ddTHH:mm` is 16 characters; anything longer has seconds.
        if text.count > 16 { pattern += ":ss" }
        let fractionRange = match.range(at: 2)
        if fractionRange.location != NSNotFound { pattern += "." + String(repeating: "S", count: fractionRange.length) }
        return pattern
    }

    /// Formatters are costly to create and rows ask for them on every render. The shape
    /// expression bounds the patterns (two separators, seconds or not, nine fraction
    /// lengths), so the cache stays small.
    @MainActor private static var cachedFormatters: [String: DateFormatter] = [:]

    @MainActor private static func formatter(pattern: String, timeZone: TimeZone) -> DateFormatter {
        // A formatter keeps the time zone it was made in; the dates follow the device's
        // current one, as `combining` does, after a trip across time zones too.
        if let cachedFormatter = cachedFormatters[pattern] {
            if cachedFormatter.timeZone != timeZone { cachedFormatter.timeZone = timeZone }
            return cachedFormatter
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        // Setting the calendar brings its own time zone, so the zone comes after it.
        formatter.timeZone = timeZone
        // A day whose clocks go forward at midnight, as in Egypt and Chile, has no 0:00: a strict formatter reads no date
        // there, this one the day's first moment. `parse` refuses a date that does not write back as it was typed.
        formatter.isLenient = true
        formatter.dateFormat = pattern
        cachedFormatters[pattern] = formatter
        return formatter
    }
}

/// The constant pattern of `PropertyDateText`; `StaticPatternTests` compiles it.
enum PropertyDateTextPattern: String, StaticPatternSet {
    /// At most 9 fraction digits (`\d{1,9}`): fractions longer than nanoseconds are not dates any app writes.
    case shapeExpression = #"^\d{4}-\d{2}-\d{2}(?:([T ])\d{2}:\d{2}(?::\d{2}(?:\.(\d{1,9}))?)?)?$"#
}
