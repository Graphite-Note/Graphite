/**
 * File: MacPointerDensityTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The Mac's chrome is sized for a pointer: bars and controls take the Mac's control size instead of a
 *              finger's 44 points, the sidebar's lists follow the system's sidebar row size, and an open section's fold
 *              chevron shows only while the pointer is over its header.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacPointerDensityTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    func testTheMacsBarsAndControlsTakeThePointersSizesNotAFingers() {
        XCTAssertEqual(GraphiteChrome.minimumTarget, 28)
        XCTAssertEqual(GraphiteChrome.barHeight, 32)
        XCTAssertEqual(NoteTitleAddProperty.buttonHeight, 28)
        XCTAssertEqual(CalendarMonthGrid.touchTargetSide, 28)
        XCTAssertGreaterThan(CalendarMonthGrid.dayRowHeight, CalendarMonthGrid.dayDiameter, "Room between the day circles.")
    }

    func testTheSidebarsListsTakeTheSystemsSidebarRowHeight() {
        let outlineView = NSOutlineView()
        outlineView.style = .sourceList
        outlineView.rowSizeStyle = .default
        XCTAssertEqual(FileTreeMetrics.rowHeight(for: .regular), outlineView.rowHeight, "The AppKit file tree's row height at the same setting.")
        XCTAssertEqual(FileTreeMetrics.rowHeight(for: .compact), FileTreeMetrics.rowHeight(for: .regular))
    }

    func testAnOpenSectionsChevronShowsOnlyWhileThePointerIsOverItsHeader() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "# One\nhidden one\nhidden two\n# Two\nvisible\n")
        fixture = editor
        editor.coordinator.foldTracking.scanIfWaiting()
        editor.textView.layoutSubtreeIfNeeded()
        editor.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        editor.coordinator.positionFoldButtons(in: editor.textView)
        let chevrons = editor.textView.subviews.compactMap { subview in subview as? NSButton }.filter { button in button.title != "…" }
        let one = try XCTUnwrap(chevrons.first { chevron in chevron.accessibilityLabel() == "Fold One" })
        let two = try XCTUnwrap(chevrons.first { chevron in chevron.accessibilityLabel() == "Fold Two" })
        XCTAssertEqual(one.alphaValue, 0, "Hidden with the pointer elsewhere.")
        XCTAssertEqual(two.alphaValue, 0)

        let overOne = editor.textView.convert(CGPoint(x: 200, y: one.frame.midY), to: nil)
        editor.coordinator.foldButtons.pointerMoved(to: overOne, in: editor.textView)
        XCTAssertEqual(one.alphaValue, MacEditorFoldButtons.openChevronAlphaUnderPointer, accuracy: 0.01)
        XCTAssertEqual(two.alphaValue, 0)
        editor.coordinator.foldButtons.pointerLeft()
        XCTAssertEqual(one.alphaValue, 0)

        editor.session.foldedKeys.insert(try XCTUnwrap(editor.coordinator.foldTracking.regionsByStart(foldedKeys: []).values.first { region in
            region.headerRange.location == 0 }).key)
        editor.coordinator.applyFolds(in: editor.textView)
        editor.coordinator.positionFoldButtons(in: editor.textView)
        let foldedOne = try XCTUnwrap(editor.textView.subviews.compactMap { subview in subview as? NSButton }.first { button in
            button.accessibilityLabel() == "Unfold One" && button.title != "…" })
        XCTAssertEqual(foldedOne.alphaValue, 1, "A folded section's chevron always shows.")
    }

    /// The chevron that shows under the pointer folds its section when clicked, and the folded section's chevron unfolds it
    /// (Docs/Mac-UX-todo.md section 15: the review's pictures had no pointer over a heading).
    func testClickingAHeadingsChevronFoldsItsSectionAndClickingAgainUnfoldsIt() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "# One\nhidden one\nhidden two\n# Two\nvisible\n")
        fixture = editor
        editor.coordinator.foldTracking.scanIfWaiting()
        editor.textView.layoutSubtreeIfNeeded()
        editor.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        editor.coordinator.positionFoldButtons(in: editor.textView)
        func chevron(labelled label: String) -> NSButton? {
            editor.textView.subviews.compactMap { subview in subview as? NSButton }.first { button in
                button.accessibilityLabel() == label && button.title != "…"
            }
        }
        XCTAssertTrue(editor.session.foldedKeys.isEmpty)
        try XCTUnwrap(chevron(labelled: "Fold One")).performClick(nil)
        XCTAssertEqual(editor.session.foldedKeys.count, 1, "Clicking folds the heading's section")
        try XCTUnwrap(chevron(labelled: "Unfold One")).performClick(nil)
        XCTAssertTrue(editor.session.foldedKeys.isEmpty, "Clicking again unfolds it")
    }

    /// Settings › Appearance drew its accent swatches as 32-point discs in 40-point rings, a phone's size, where System
    /// Settings draws its own at about 16 points (seen 2026-12-14, Docs/Mac-UX-todo.md section 14).
    func testTheAccentSwatchesAreAMacControlsSizeOnTheMacOnly() {
        XCTAssertEqual(AccentColorGrid.swatchSide(on: .mac), 20)
        XCTAssertEqual(AccentColorGrid.swatchSide(on: .pad), 32)
        XCTAssertEqual(AccentColorGrid.swatchSide(on: .phone), 32)
    }
}
#endif
