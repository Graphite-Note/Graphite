/**
 * File: WhatsNewTests.swift
 * -------------------------
 * Layer: Tests
 * Description: The release history this build bundles reads in full and lists something on every device,
 *              the What's New page draws it, one window opens it after an update, and a page counts as shown once it is in a window.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import GraphiteCore
import GraphiteTestSupport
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

    #if os(macOS)
    func testAViewLaidOutOutsideAWindowHasNotArrivedAndOnePutInAWindowArrivesOnce() async throws {
        var arrivals = 0
        let hostingView = NSHostingView(rootView: Color.clear.frame(width: 100, height: 100).background { WindowArrivalReader { arrivals += 1 } })
        hostingView.layoutSubtreeIfNeeded()
        try await expectThroughout(seconds: 0.2, "nothing arrives outside a window") { arrivals == 0 }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        try await waitUntil("the view is in the window") { arrivals == 1 }
        window.contentView = NSView()
        window.contentView = hostingView
        try await expectThroughout(seconds: 0.2, "it arrives once") { arrivals == 1 }
    }
    #endif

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
