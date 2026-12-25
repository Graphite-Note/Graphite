/**
 * File: VaultDaysTests.swift
 * -------------------------
 * Layer: Tests
 * Description: The calendar the vault's days are counted in stays Gregorian on a device set to another calendar.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class VaultDaysTests: XCTestCase {
    /// On a Mac set to the Japanese calendar a birthday picked in 1980 was written as 2073.
    @MainActor func testADatePickedBeforeThisEraKeepsItsYearOnTheJapaneseCalendar() throws {
        let original = try XCTUnwrap(PropertyDateText.parse("2026-12-22T09:30:15"))
        let picked = try XCTUnwrap(PropertyDateText.parse("1980-05-05T09:30")).date
        for identifier in [Calendar.Identifier.japanese, .buddhist, .republicOfChina, .gregorian] {
            var personal = Calendar(identifier: identifier)
            personal.timeZone = .current
            for pickerShowsTime in [true, false] {
                let combined = PropertyDateText.combining(pickedDate: picked, original: original.date, pickerShowsTime: pickerShowsTime,
                                                          personalCalendar: personal)
                XCTAssertEqual(PropertyDateText.text(for: combined, pattern: original.pattern), "1980-05-05T09:30:15", "\(identifier)")
            }
        }
    }

    /// A device set to the Buddhist or the Japanese calendar named and dated event notes 2569 or 0008.
    func testTheVaultsDaysAreGregorianWhateverTheDevicesCalendar() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Bangkok"))
        for identifier in [Calendar.Identifier.buddhist, .japanese, .gregorian] {
            var personal = Calendar(identifier: identifier)
            personal.timeZone = zone
            personal.firstWeekday = 7
            let calendar = Calendar.vaultDays(following: personal)
            // 20:00 UTC on 21 December 2026 is already the 22nd in Bangkok.
            let instant = Date(timeIntervalSince1970: 1_797_883_200)
            XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: instant), DateComponents(year: 2026, month: 12, day: 22), "\(identifier)")
            XCTAssertEqual(calendar.firstWeekday, 7, "The person's own week stays.")
        }
    }

    /// A day chosen in the Calendar panel, at a time that day skips, opened the next day's note.
    func testADayAtATimeItSkipsStaysThatDay() throws {
        // Lord Howe goes from 2:00 to 2:30, Cairo from 0:00 to 1:00, Nuuk from 23:00 to 0:00 of the next day.
        let skippedTimes: [(zone: String, day: CalendarDay, hour: Int, minute: Int, shownTime: DateComponents)] = [
            ("Australia/Lord_Howe", CalendarDay(year: 2026, month: 10, day: 4), 2, 10, DateComponents(hour: 2, minute: 40)),
            ("Africa/Cairo", CalendarDay(year: 2026, month: 4, day: 24), 0, 10, DateComponents(hour: 1, minute: 10)),
            ("America/Nuuk", CalendarDay(year: 2026, month: 3, day: 28), 23, 30, DateComponents(hour: 0, minute: 0)),
            ("Pacific/Kiritimati", CalendarDay(year: 2026, month: 3, day: 28), 23, 30, DateComponents(hour: 23, minute: 30)),
        ]
        for skipped in skippedTimes {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: skipped.zone))
            let moment = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: skipped.hour, minute: skipped.minute)))
            let date = try XCTUnwrap(skipped.day.date(atTimeOf: moment, in: calendar))
            XCTAssertEqual(CalendarDay(date, in: calendar), skipped.day, skipped.zone)
            XCTAssertEqual(calendar.dateComponents([.hour, .minute], from: date), skipped.shownTime, skipped.zone)
        }
    }

    /// The Calendar panel's day and a base's calendar were headed with another calendar's day over Gregorian cells.
    func testADaysNameIsInTheCalendarAskedForNotTheDevices() throws {
        var persian = Calendar(identifier: .persian)
        persian.timeZone = .gmt
        // 12:00 UTC on 22 December 2026.
        let instant = Date(timeIntervalSince1970: 1_797_940_800)
        var style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: persian).month(.wide).day()
        style.timeZone = .gmt
        XCTAssertEqual(instant.formatted(style, in: Calendar.vaultDays(following: persian)), "December 22")
        XCTAssertNotEqual(instant.formatted(style), "December 22", "The device's own calendar names another day.")
    }
}
