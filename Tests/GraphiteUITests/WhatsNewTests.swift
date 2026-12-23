/**
 * File: WhatsNewTests.swift
 * -------------------------
 * Layer: Tests
 * Description: The release history this build bundles reads in full and lists something on every device,
 *              the What's New page draws it, and one window opens it after an update.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import GraphiteCore
import SwiftUI
import XCTest
@testable import GraphiteUI

@MainActor
final class WhatsNewTests: XCTestCase {
    /// ReleaseNotes.md as bundled: a line the grammar refuses fails here rather than emptying the page.
    func testTheBundledReleaseNotesReadInFullAndListSomethingOnEveryDevice() throws {
        let history = try ReleaseHistory.readBundled()
        XCTAssertFalse(history.versions.isEmpty)
        for platform in ReleaseNotePlatform.allCases {
            XCTAssertFalse(history.applying(to: platform).versions.isEmpty, "nothing listed for \(platform)")
        }
        XCTAssertEqual(ReleaseHistory.bundledForThisDevice, history.applying(to: .thisDevice))
    }

    func testThePageDrawsTheBundledHistoryWithGroupsMarkedNew() throws {
        let history = try ReleaseHistory.readBundled().applying(to: .thisDevice)
        let olderMoment = try XCTUnwrap(history.versions.last?.groups.last?.moment)
        let renderer = ImageRenderer(content: WhatsNewPage(history: history, newSince: olderMoment).frame(width: 600, height: 800))
        XCTAssertNotNil(renderer.cgImage, "the page draws")
    }

    func testOfSeveralWindowsReopeningAtOnceOnlyTheFirstOpensIt() {
        let opening = WhatsNewOpening()
        XCTAssertTrue(opening.take())
        XCTAssertFalse(opening.take())
        XCTAssertFalse(opening.take())
    }

    func testAGroupsDateIsTheSameOnADeviceSetToAnotherCalendar() throws {
        let timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Zurich"))
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let moment = try XCTUnwrap(ReleaseMoment(buildNumber: "20261128.1405"))
        let timed = ReleaseNoteGroup(heading: "2026-11-28 14:05", moment: moment, entries: [])
        let dated = ReleaseNoteGroup(heading: "2026-11-28", moment: moment, entries: [])
        for identifier in [Calendar.Identifier.gregorian, .buddhist, .japanese, .hebrew, .islamicUmmAlQura] {
            var personal = Calendar(identifier: identifier)
            personal.timeZone = timeZone
            XCTAssertEqual(timed.date(following: personal), gregorian.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 14, minute: 5)), "\(identifier)")
            XCTAssertEqual(dated.date(following: personal), gregorian.date(from: DateComponents(year: 2026, month: 11, day: 28)), "\(identifier)")
        }
    }
}
