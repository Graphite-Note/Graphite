/**
 * File: VaultDaysTests.swift
 * -------------------------
 * Layer: Tests
 * Description: The calendar the vault's days are counted in stays Gregorian on a device set to another calendar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class VaultDaysTests: XCTestCase {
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
}
