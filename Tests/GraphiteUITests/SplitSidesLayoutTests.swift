/**
 * File: SplitSidesLayoutTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The documents area's sides: how a split divides its length, and a side that stays the same view when the
 *              other opens beside it or closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class SplitSidesLayoutTests: XCTestCase {
    func testTheDividerAndTheTwoSidesTakeTheWholeLength() {
        let lengths = SplitSidesLayout.lengths(of: 1_005, fraction: 0.3, dividerThickness: 5)
        XCTAssertEqual(lengths[0], 300, accuracy: 0.001)
        XCTAssertEqual(lengths[1], 5)
        XCTAssertEqual(lengths[2], 700, accuracy: 0.001)
        XCTAssertEqual(SplitSidesLayout.availableLength(of: 0, dividerThickness: 5), 1, "Never nothing, which a drag would divide by.")
    }

    #if os(macOS)
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        TabTestBed.close(windows)
        windows.removeAll()
    }

    /// The row of tabs scrolls in a view SwiftUI makes for it, so a side made again has another one. The side that stays
    /// keeps two tabs, as the Mac shows no row for one (`TabBarVisibility`).
    func testASideKeepsItsViewsWhenTheOtherOpensBesideItAndCloses() async throws {
        let bed = try await TabTestBed.make(notes: ["Staying", "Beside", "Behind"], for: self)
        let workspace = bed.workspace
        workspace.activateTab(bed.tabs[0])
        let window = TabTestBed.window(width: 1_100, height: 700, showing: NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        windows.append(window)
        try await waitUntil("the first note is shown") { TabTestBed.shownNoteTitles(in: window) == ["Staying"] }
        let tabRow = try XCTUnwrap(Self.firstTabRow(in: window))

        workspace.splitRight()
        workspace.moveTabToOtherGroup(bed.tabs[1])
        try await waitUntil("both notes are shown") { TabTestBed.shownNoteTitles(in: window).count == 2 }
        XCTAssertTrue(Self.firstTabRow(in: window) === tabRow, "Opening the other side keeps this one's views.")

        await workspace.closeGroup(try XCTUnwrap(workspace.layout.groups.last?.id))
        try await waitUntil("the first note is alone") { TabTestBed.shownNoteTitles(in: window) == ["Staying"] }
        XCTAssertTrue(Self.firstTabRow(in: window) === tabRow, "Closing the other side keeps this one's views.")
    }

    /// The scroll view of the first side's row of tabs: as low as the bar, and the furthest to the left.
    private static func firstTabRow(in window: NSWindow) -> NSScrollView? {
        func scrollViews(in view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews) }
        return window.contentView.map(scrollViews)?
            .filter { scrollView in scrollView.frame.height > 0 && scrollView.frame.height <= GraphiteChrome.barHeight }
            .min { first, second in first.convert(NSPoint.zero, to: nil).x < second.convert(NSPoint.zero, to: nil).x }
    }
    #endif
}
