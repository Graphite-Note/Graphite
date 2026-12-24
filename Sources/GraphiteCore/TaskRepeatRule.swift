/**
 * File: TaskRepeatRule.swift
 * --------------------------
 * Layer: Core
 * Description: How often a task repeats, read from the words after 🔁 as the Tasks plugin reads them (`every week on Friday`,
 *              `every month on the last`, `every 3 days when done`), and the day it is due next.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A repeat rule in the words the Tasks plugin takes. Words it does not know give no rule, so the task is ticked as any
/// other: a wrong next day would be worse than none.
public struct TaskRepeatRule: Equatable, Sendable {
    enum Unit: Sendable { case day, week, month, year }

    /// A weekday of a month: the first Monday, the last Friday (`position` -1), the last but one (-2).
    struct WeekdayOfMonth: Hashable, Sendable {
        let position: Int
        let weekday: Int
    }

    private(set) var unit = Unit.day
    private(set) var interval = 1
    /// ISO weekdays, Monday 1 to Sunday 7, of a weekly rule.
    private(set) var weekdays: Set<Int> = []
    /// Days of the month, counted from its end when negative.
    private(set) var monthDays: Set<Int> = []
    private(set) var weekdaysOfMonth: Set<WeekdayOfMonth> = []
    /// The months of a yearly rule that names them.
    private(set) var months: Set<Int> = []
    /// Counted from the day the task is done, not from the day it was due.
    public private(set) var countsFromCompletion = false

    private static let weekdayNames = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    /// Periods looked through for a day that exists: a month's 31st is at most two months away, and a year's 29 February
    /// eight years. A longer interval may skip it more often.
    private static let maximumPeriodCount = 60

    /// Reads the words after 🔁; nil when they are no rule.
    public init?(words: String) {
        var tokens = words.lowercased().replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: "!", with: " ")
            .split(separator: " ").map(String.init)
        if tokens.suffix(2) == ["when", "done"] {
            countsFromCompletion = true
            tokens.removeLast(2)
        }
        guard tokens.first == "every", tokens.count > 1 else { return nil }
        tokens.removeFirst()
        if let count = Int(tokens[0]) {
            guard (1...999).contains(count), tokens.count > 1 else { return nil }
            interval = count
            tokens.removeFirst()
        }
        guard readPeriod(&tokens), readPlaces(&tokens), tokens.isEmpty else { return nil }
    }

    /// Reads the unit, or the weekdays or months that stand for one.
    private mutating func readPeriod(_ tokens: inout [String]) -> Bool {
        let word = tokens[0]
        switch word {
        case "day", "days": unit = .day
        case "week", "weeks": unit = .week
        case "month", "months": unit = .month
        case "year", "years": unit = .year
        case "weekday", "weekdays":
            unit = .week
            weekdays = [1, 2, 3, 4, 5]
        default:
            if Self.position(of: word, in: Self.weekdayNames) != nil {
                unit = .week
                weekdays = Self.takeNames(Self.weekdayNames, from: &tokens)
            } else if Self.position(of: word, in: Self.monthNames) != nil {
                unit = .year
                months = Self.takeNames(Self.monthNames, from: &tokens)
            } else {
                return false
            }
            return true
        }
        tokens.removeFirst()
        return true
    }

    /// Reads `on Friday`, `on the 1st and 15th`, `on the last Friday`.
    private mutating func readPlaces(_ tokens: inout [String]) -> Bool {
        guard tokens.first == "on" else { return true }
        tokens.removeFirst()
        var readCount = 0
        while let word = tokens.first {
            if word == "the" || word == "and" || word == "on" {
                tokens.removeFirst()
                continue
            }
            readCount += 1
            if let weekday = Self.position(of: word, in: Self.weekdayNames) {
                guard unit == .week else { return false }
                weekdays.insert(weekday)
                tokens.removeFirst()
            } else {
                guard unit == .month || !months.isEmpty, let position = Self.takeOrdinal(from: &tokens) else { return false }
                if let weekday = tokens.first.flatMap({ name in Self.position(of: name, in: Self.weekdayNames) }) {
                    guard abs(position) <= 5 else { return false }
                    weekdaysOfMonth.insert(WeekdayOfMonth(position: position, weekday: weekday))
                    tokens.removeFirst()
                } else {
                    monthDays.insert(position)
                }
            }
        }
        return readCount > 0
    }

    private static func takeNames(_ names: [String], from tokens: inout [String]) -> Set<Int> {
        var taken: Set<Int> = []
        while let word = tokens.first {
            if let position = position(of: word, in: names) { taken.insert(position) } else if word != "and" { break }
            tokens.removeFirst()
        }
        return taken
    }

    /// `1st`, `22nd`, `last`, `2nd last`.
    private static func takeOrdinal(from tokens: inout [String]) -> Int? {
        guard let word = tokens.first else { return nil }
        if word == "last" {
            tokens.removeFirst()
            return -1
        }
        guard ["st", "nd", "rd", "th"].contains(where: word.hasSuffix), let number = Int(word.dropLast(2)), (1...31).contains(number) else { return nil }
        tokens.removeFirst()
        guard tokens.first == "last" else { return number }
        tokens.removeFirst()
        return -number
    }

    /// The name's place, from 1; a plural or a name of three letters is the name too.
    private static func position(of word: String, in names: [String]) -> Int? {
        names.firstIndex { name in word == name || word == name + "s" || (word.count == 3 && name.hasPrefix(word)) }.map { index in index + 1 }
    }

    // MARK: The next day

    /// Days are counted without hours, so no day of a clock change is shorter.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }()

    /// The first day of the rule after `day`; nil when none comes, as for a 31 February.
    public func day(after day: CalendarDay) -> CalendarDay? {
        switch unit {
        case .day: return day.adding(days: interval, in: Self.calendar)
        case .week: return dayOfAWeek(after: day)
        case .month:
            if monthDays.isEmpty && weekdaysOfMonth.isEmpty { return Self.adding(months: interval, to: day) }
            return firstDay(after: day) { step in
                let monthsFromYearZero = day.year * 12 + day.month - 1 + step * interval
                return daysOfRule(inMonth: monthsFromYearZero % 12 + 1, of: monthsFromYearZero / 12, unlessNamed: day.day)
            }
        case .year:
            if months.isEmpty { return Self.adding(months: 12 * interval, to: day) }
            return firstDay(after: day) { step in
                months.sorted().flatMap { month in daysOfRule(inMonth: month, of: day.year + step * interval, unlessNamed: day.day) }
            }
        }
    }

    private func dayOfAWeek(after day: CalendarDay) -> CalendarDay {
        guard !weekdays.isEmpty else { return day.adding(days: 7 * interval, in: Self.calendar) }
        let weekday = Self.isoWeekday(of: day)
        if let laterThisWeek = weekdays.filter({ candidate in candidate > weekday }).min() {
            return day.adding(days: laterThisWeek - weekday, in: Self.calendar)
        }
        return day.adding(days: 7 * interval - weekday + (weekdays.min() ?? weekday), in: Self.calendar)
    }

    private func firstDay(after day: CalendarDay, in candidates: (_ step: Int) -> [CalendarDay]) -> CalendarDay? {
        for step in 0..<Self.maximumPeriodCount {
            if let found = candidates(step).filter({ candidate in candidate > day }).min() { return found }
        }
        return nil
    }

    /// The rule's days in a month; `namelessDay` when the rule names months only.
    private func daysOfRule(inMonth month: Int, of year: Int, unlessNamed namelessDay: Int) -> [CalendarDay] {
        let dayCount = Self.dayCount(ofMonth: month, of: year)
        let namedDays = monthDays.isEmpty && weekdaysOfMonth.isEmpty ? [namelessDay] : monthDays
        var days = namedDays.map { number in number > 0 ? number : dayCount + 1 + number }
        let firstWeekday = Self.isoWeekday(of: CalendarDay(year: year, month: month, day: 1))
        for place in weekdaysOfMonth {
            let firstDay = 1 + (place.weekday - firstWeekday + 7) % 7
            let lastDay = firstDay + (dayCount - firstDay) / 7 * 7
            days.append(place.position > 0 ? firstDay + 7 * (place.position - 1) : lastDay + 7 * (place.position + 1))
        }
        return days.filter { number in (1...dayCount).contains(number) }.map { number in CalendarDay(year: year, month: month, day: number) }
    }

    /// The same day some months later, or the month's last when it is shorter: the 31st goes to 28 February.
    private static func adding(months: Int, to day: CalendarDay) -> CalendarDay {
        let monthsFromYearZero = day.year * 12 + day.month - 1 + months
        let year = monthsFromYearZero / 12, month = monthsFromYearZero % 12 + 1
        return CalendarDay(year: year, month: month, day: min(day.day, dayCount(ofMonth: month, of: year)))
    }

    private static func dayCount(ofMonth month: Int, of year: Int) -> Int {
        CalendarDay(year: year, month: month, day: 1).startDate(in: calendar).flatMap { start in calendar.range(of: .day, in: .month, for: start)?.count } ?? 28
    }

    private static func isoWeekday(of day: CalendarDay) -> Int {
        // Calendar counts from Sunday, 1.
        let weekday = day.startDate(in: calendar).map { start in calendar.component(.weekday, from: start) } ?? 2
        return (weekday + 5) % 7 + 1
    }
}
