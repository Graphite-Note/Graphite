/**
 * File: NoteEntityDates.swift
 * ---------------------------
 * Layer: Core
 * Description: Dates written as numbers in a property or a file name, written out in full where they can be read only
 *              one way, so a question about a day finds its note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Writes out dates that a note has as numbers: `2026-11-03` becomes "Tuesday, November 3, 2026" in the language of
/// `locale`. A date that can be read two ways (`03-04-2026`) gives nothing and stays as it is written.
struct NoteEntityDates {
    private static let fileNamePattern = NoteEntityDatePattern.inFileName.compiled()
    private static let propertyPattern = NoteEntityDatePattern.wholePropertyValue.compiled()

    let locale: Locale

    /// Every date in the file name, in order, without repeats.
    func fullDates(inFileName fileName: String) -> [String] {
        var dates: [String] = []
        for match in Self.fileNamePattern.matches(in: fileName, range: NSRange(location: 0, length: (fileName as NSString).length)) {
            guard let date = fullDate(of: match, in: fileName as NSString), !dates.contains(date) else { continue }
            dates.append(date)
        }
        return dates
    }

    /// The date a property's value is; nil for a value that is more than a date and its time, and for a number
    /// (`20261103` in a property may be an order's).
    func fullDate(ofPropertyValue value: String) -> String? {
        let source = value as NSString
        guard source.length <= 40 else { return nil }
        let match = Self.propertyPattern.firstMatch(in: value, range: NSRange(location: 0, length: source.length))
        return match.flatMap { match in fullDate(of: match, in: source) }
    }

    /// The groups of both patterns: year, month and day where the year comes first; day or month, the other, and the
    /// year where it comes last; and, in a file name, year, month and day written together.
    private func fullDate(of match: NSTextCheckingResult, in source: NSString) -> String? {
        func number(_ group: Int) -> Int? {
            guard group < match.numberOfRanges, match.range(at: group).location != NSNotFound else { return nil }
            return Int(source.substring(with: match.range(at: group)))
        }
        if let year = number(1), let month = number(3), let day = number(4) { return fullDate(year: year, month: month, day: day) }
        if let first = number(5), let second = number(7), let year = number(8) {
            let dayFirst = fullDate(year: year, month: second, day: first), monthFirst = fullDate(year: year, month: first, day: second)
            // Both readings exist: only when they are the same day is there one way to read it.
            if let dayFirst, let monthFirst { return dayFirst == monthFirst ? dayFirst : nil }
            return dayFirst ?? monthFirst
        }
        if let year = number(9), let month = number(10), let day = number(11) { return fullDate(year: year, month: month, day: day) }
        return nil
    }

    private func fullDate(year: Int, month: Int, day: Int) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = DateComponents(calendar: calendar, timeZone: .gmt, year: year, month: month, day: day)
        guard components.isValidDate, let date = calendar.date(from: components) else { return nil }
        return date.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: .gmt))
    }
}

/// The constant patterns of `NoteEntityDates`; `StaticPatternTests` compiles every case. Years are of four digits.
enum NoteEntityDatePattern: String, StaticPatternSet {
    /// `2026-11-03`, `2026.11.3`, `3 11 2026` and `20261103`, not inside a longer number.
    case inFileName = #"""
        (?<![0-9])(?:([12][0-9]{3})([-._\ ])([0-9]{1,2})\2([0-9]{1,2})
        |([0-9]{1,2})([-._\ ])([0-9]{1,2})\6([12][0-9]{3})
        |((?:19|20)[0-9]{2})([0-9]{2})([0-9]{2}))(?![0-9])
        """#
    /// A date alone, or with its time: `2026-11-03`, `2026-11-03T14:30`, `3/11/2026`.
    case wholePropertyValue = #"""
        ^(?:([12][0-9]{3})([-./])([0-9]{1,2})\2([0-9]{1,2})(?:[T\ ][0-9]{1,2}:[0-9:.]{2,12}(?:Z|[+-][0-9:]{2,6})?)?
        |([0-9]{1,2})([-./])([0-9]{1,2})\6([12][0-9]{3}))$
        """#

    var options: NSRegularExpression.Options { [.allowCommentsAndWhitespace] }
}
