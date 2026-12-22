/**
 * File: NoticeBannerTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A notice over the document leaves by itself once there was time to read it, and a new one gets its own time.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import XCTest
import AppKit
import SwiftUI
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class NoticeBannerTests: XCTestCase {
    @Observable final class Model { var notice: String? }

    private struct Host: View {
        @Bindable var model: Model
        let clock: ManualClock
        var body: some View { NoticeBanner(notice: $model.notice, clock: clock) }
    }

    func testALongerNoticeStaysLonger() {
        XCTAssertEqual(NoticeBanner.shownTime(for: "Saved"), .milliseconds(4400))
        XCTAssertEqual(NoticeBanner.shownTime(for: Array(repeating: "word", count: 30).joined(separator: " ")), .seconds(16))
    }

    func testANoticeLeavesOnceItWasRead() async throws {
        let model = Model(), clock = ManualClock()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: Host(model: model, clock: clock))
        window.showInvisibly()
        defer { window.close() }
        model.notice = "One two three"
        try await waitUntil("the wait begins") { clock.pendingSleepDurations == [.milliseconds(5200)] }
        clock.advance(by: .seconds(5))
        // Another notice gets its whole time.
        model.notice = "Another notice"
        try await waitUntil("the wait begins again") { clock.pendingSleepDurations == [.milliseconds(4800)] }
        XCTAssertEqual(model.notice, "Another notice")
        clock.advance(by: .milliseconds(4800))
        try await waitUntil("the notice has left") { model.notice == nil }
    }
}
