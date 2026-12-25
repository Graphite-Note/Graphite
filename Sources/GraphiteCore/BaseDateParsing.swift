/**
 * File: BaseDateParsing.swift
 * ---------------------------
 * Layer: Core
 * Description: Reads the dates and durations a base's formulas and properties are written with, as Obsidian does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Parses the date strings Obsidian accepts: `YYYY-MM-DD`, optionally followed by a
/// time (`HH:mm`, `HH:mm:ss`, fractional seconds) after a space or `T`, optionally with
/// a `Z` or `±HH:mm` offset after the time. Values without an offset are local wall-clock
/// times. Text that JavaScript's `Date` rejects, such as `12:75` or `2025-01-01Z`, is not a date.
public enum BaseDateParsing {
    private static let datePattern = BaseDateParsingPattern.datePattern.compiled()

    public static func date(from text: String, calendar: Calendar) -> BaseDate? {
        let trimmedText = text.trimmingCharacters(in: .whitespaces)
        let foundationText = trimmedText as NSString
        guard let match = datePattern.firstMatch(in: trimmedText, range: NSRange(location: 0, length: foundationText.length)) else { return nil }
        func component(_ groupIndex: Int) -> String? {
            let range = match.range(at: groupIndex)
            return range.location == NSNotFound ? nil : foundationText.substring(with: range)
        }
        guard let year = component(1).flatMap(Int.init), let month = component(2).flatMap(Int.init), let day = component(3).flatMap(Int.init),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents(year: year, month: month, day: day)
        let hasTime = component(4) != nil
        let offsetText = component(8)
        // Obsidian reads an offset only after a time. A date-only value sits at midnight
        // in the device zone, so midnight in another zone would show as a different day.
        if offsetText != nil, !hasTime { return nil }
        if hasTime {
            guard let hour = component(4).flatMap(Int.init), let minute = component(5).flatMap(Int.init) else { return nil }
            let second = component(6).flatMap(Int.init) ?? 0
            // Calendar.date(from:) would roll 12:75 over to 13:15; JavaScript rejects it.
            guard (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return nil }
            components.hour = hour
            components.minute = minute
            components.second = second
            if let fraction = component(7) {
                let milliseconds = Int(fraction.prefix(3).padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
                components.nanosecond = milliseconds * 1_000_000
            }
        }
        var parsingCalendar = calendar
        var offsetSeconds = 0
        if let offsetText {
            guard let writtenOffsetSeconds = Self.offsetSeconds(from: offsetText) else { return nil }
            // The offset is applied arithmetically: TimeZone(secondsFromGMT:) rejects
            // offsets beyond ±18 hours, which ISO 8601 and JavaScript accept.
            parsingCalendar.timeZone = .gmt
            offsetSeconds = writtenOffsetSeconds
        }
        guard let wallClockDate = parsingCalendar.date(from: components) else { return nil }
        // Another day than the written one is a day no month has, such as February 30, or an hour the clocks skip just
        // before midnight, as in Greenland: that one is read as the hour after, as JavaScript does.
        if parsingCalendar.component(.day, from: wallClockDate) != day {
            guard hasTime, let writtenDay = parsingCalendar.date(from: DateComponents(year: year, month: month, day: day)),
                  parsingCalendar.component(.day, from: writtenDay) == day else { return nil }
        }
        return BaseDate(date: wallClockDate.addingTimeInterval(-Double(offsetSeconds)), hasTime: hasTime)
    }

    /// A date written as digits alone, `YYYYMMDD` or `YYYYMMDDHHmm`, as notes are named by their time. Only the function
    /// `date()` reads it, as in Obsidian: a property that holds such digits is a number.
    static func date(fromDigits text: String, calendar: Calendar) -> BaseDate? {
        let digits = Array(text.trimmingCharacters(in: .whitespaces))
        guard digits.count == 8 || digits.count == 12, digits.allSatisfy({ digit in ("0"..."9").contains(digit) }) else { return nil }
        let day = String(digits[..<4]) + "-" + String(digits[4..<6]) + "-" + String(digits[6..<8])
        return date(from: digits.count == 8 ? day : day + "T" + String(digits[8..<10]) + ":" + String(digits[10...]), calendar: calendar)
    }

    /// Seconds east of UTC for `Z`, `±HH:mm` or `±HHmm`; nil when the hours or minutes
    /// are out of range.
    private static func offsetSeconds(from text: String) -> Int? {
        if text == "Z" { return 0 }
        let sign = text.hasPrefix("-") ? -1 : 1
        let digits = text.dropFirst().replacingOccurrences(of: ":", with: "")
        // `+05` is hours alone, as the date detection (`BaseFileRecord`) accepts it.
        guard digits.count == 4 || digits.count == 2, let hours = Int(digits.prefix(2)), let minutes = digits.count == 4 ? Int(digits.suffix(2)) : 0,
              (0...23).contains(hours), (0...59).contains(minutes) else { return nil }
        return sign * (hours * 3600 + minutes * 60)
    }
}

/// Parses duration strings such as `1 day`, `7d`, `1M`, `2h 30m` or ISO 8601 `P1DT2H`.
public enum BaseDurationParsing {
    private static let partPattern = BaseDurationParsingPattern.partPattern.compiled()
    private static let isoPattern = BaseDurationParsingPattern.isoPattern.compiled()

    private enum Unit {
        case year, month, week, day, hour, minute, second, millisecond
    }

    /// moment.js units: `M` is a month and `m` a minute; longer names ignore case.
    private static func unit(named name: String) -> Unit? {
        switch name {
        case "y": return .year
        case "M": return .month
        case "w": return .week
        case "d": return .day
        case "h": return .hour
        case "m": return .minute
        case "s": return .second
        case "ms": return .millisecond
        default: break
        }
        switch name.lowercased() {
        case "yr", "yrs", "year", "years": return .year
        case "mo", "month", "months": return .month
        case "wk", "wks", "week", "weeks": return .week
        case "day", "days": return .day
        case "hr", "hrs", "hour", "hours": return .hour
        case "min", "mins", "minute", "minutes": return .minute
        case "sec", "secs", "second", "seconds": return .second
        case "millisecond", "milliseconds": return .millisecond
        default: return nil
        }
    }

    public static func duration(from text: String) -> BaseDuration? {
        let trimmedText = text.trimmingCharacters(in: .whitespaces)
        guard !trimmedText.isEmpty else { return nil }
        if trimmedText.uppercased().hasPrefix("P") || trimmedText.uppercased().hasPrefix("-P") || trimmedText.uppercased().hasPrefix("+P") {
            return isoDuration(from: trimmedText.uppercased())
        }
        let foundationText = trimmedText as NSString
        var duration = BaseDuration()
        var consumedLength = 0
        let matches = partPattern.matches(in: trimmedText, range: NSRange(location: 0, length: foundationText.length))
        guard !matches.isEmpty else { return nil }
        for match in matches {
            // Parts must be contiguous; anything in between makes the text not a duration.
            guard match.range.location == consumedLength,
                  let amount = Double(foundationText.substring(with: match.range(at: 1))),
                  let unit = unit(named: foundationText.substring(with: match.range(at: 2))) else { return nil }
            consumedLength = NSMaxRange(match.range)
            duration = duration.adding(Self.duration(amount: amount, unit: unit))
        }
        return consumedLength == foundationText.length ? duration : nil
    }

    private static func duration(amount: Double, unit: Unit) -> BaseDuration {
        let isWhole = amount.rounded() == amount && abs(amount) < 1e9
        switch unit {
        case .year: return isWhole ? BaseDuration(months: Int(amount) * 12) : BaseDuration(milliseconds: amount * 365.2425 * BaseDuration.millisecondsPerDay)
        case .month: return isWhole ? BaseDuration(months: Int(amount)) : BaseDuration(milliseconds: amount * BaseDuration.averageDaysPerMonth * BaseDuration.millisecondsPerDay)
        case .week: return isWhole ? BaseDuration(days: Int(amount) * 7) : BaseDuration(milliseconds: amount * 7 * BaseDuration.millisecondsPerDay)
        case .day: return isWhole ? BaseDuration(days: Int(amount)) : BaseDuration(milliseconds: amount * BaseDuration.millisecondsPerDay)
        case .hour: return BaseDuration(milliseconds: amount * 3_600_000)
        case .minute: return BaseDuration(milliseconds: amount * 60_000)
        case .second: return BaseDuration(milliseconds: amount * 1_000)
        case .millisecond: return BaseDuration(milliseconds: amount)
        }
    }

    private static func isoDuration(from text: String) -> BaseDuration? {
        let foundationText = text as NSString
        guard let match = isoPattern.firstMatch(in: text, range: NSRange(location: 0, length: foundationText.length)) else { return nil }
        func isPresent(_ groupIndex: Int) -> Bool { match.range(at: groupIndex).location != NSNotFound }
        func amount(_ groupIndex: Int) -> Double {
            isPresent(groupIndex) ? Double(foundationText.substring(with: match.range(at: groupIndex))) ?? 0 : 0
        }
        // ISO 8601 needs at least one element, and a `T` must introduce at least one time
        // element: `P`, `PT` and `P1DT` are not durations (a zero one is `PT0S`).
        let dateElementGroups = [2, 3, 4, 5], timeElementGroups = [7, 8, 9]
        let hasTimeElement = timeElementGroups.contains(where: isPresent)
        guard dateElementGroups.contains(where: isPresent) || hasTimeElement, isPresent(6) == hasTimeElement else { return nil }
        var duration = BaseDuration()
        duration = duration.adding(Self.duration(amount: amount(2), unit: .year))
        duration = duration.adding(Self.duration(amount: amount(3), unit: .month))
        duration = duration.adding(Self.duration(amount: amount(4), unit: .week))
        duration = duration.adding(Self.duration(amount: amount(5), unit: .day))
        duration = duration.adding(Self.duration(amount: amount(7), unit: .hour))
        duration = duration.adding(Self.duration(amount: amount(8), unit: .minute))
        duration = duration.adding(Self.duration(amount: amount(9), unit: .second))
        let isNegative = isPresent(1) && foundationText.substring(with: match.range(at: 1)) == "-"
        return isNegative ? duration.negated() : duration
    }
}
