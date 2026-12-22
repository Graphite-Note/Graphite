/**
 * File: PaletteOverlayWindowMacTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A palette on the Mac closes when its window stops being the key window (Settings, another window or another
 *              app taken to the front), as Xcode's Open Quickly closes, and stays open while its window keeps the keys.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */
#if os(macOS)
import SwiftUI
import XCTest
@testable import GraphiteUI

/// The window's state is AppKit's and is not set through the environment in a test window, so the rule the palette's
/// overlay follows is tested here, and the closing itself in the app.
final class PaletteOverlayWindowMacTests: XCTestCase {
    func testThePaletteClosesWhenItsWindowStopsBeingKey() {
        XCTAssertTrue(PaletteOverlayWindow.closesPalette(windowWas: .key, windowIs: .active), "Settings or another of the app's windows took the keys.")
        XCTAssertTrue(PaletteOverlayWindow.closesPalette(windowWas: .key, windowIs: .inactive), "Another app came to the front.")
    }

    func testThePaletteStaysWhileItsWindowDoesNotLoseTheKeys() {
        XCTAssertFalse(PaletteOverlayWindow.closesPalette(windowWas: .inactive, windowIs: .key), "A window coming to the front keeps its palette.")
        XCTAssertFalse(PaletteOverlayWindow.closesPalette(windowWas: .active, windowIs: .key))
        XCTAssertFalse(PaletteOverlayWindow.closesPalette(windowWas: .active, windowIs: .inactive), "Only leaving the keys closes it.")
    }

    func testCommandReturnPressedRightAfterTypingWaitsForTheResultsAsReturnDoes() {
        let placements: [GraphiteUI.TabPlacement?] = [nil, .newTab, .otherGroup]
        for placement in placements {
            var submissions = PaletteSubmissionQueue()
            XCTAssertNil(submissions.submit(PaletteSubmission(placement: placement), query: "lab", isUpdating: true), "The results are for what was typed before.")
            XCTAssertEqual(submissions.takeWaiting(for: "lab"), PaletteSubmission(placement: placement))
            XCTAssertNil(submissions.takeWaiting(for: "lab"), "It is carried out once.")
        }
    }

    func testReturnPressedBeforeMoreWasTypedOpensNothing() {
        var submissions = PaletteSubmissionQueue()
        XCTAssertNil(submissions.submit(PaletteSubmission(placement: nil), query: "lab", isUpdating: true))
        XCTAssertNil(submissions.takeWaiting(for: "lab h"), "The first result for “lab h” is not the file Return was pressed for.")
        XCTAssertNil(submissions.takeWaiting(for: "lab"))
    }

    func testASubmissionWithItsResultsShownIsCarriedOutAtOnce() {
        var submissions = PaletteSubmissionQueue()
        XCTAssertEqual(submissions.submit(PaletteSubmission(placement: .newTab), query: "lab", isUpdating: false), PaletteSubmission(placement: .newTab))
        XCTAssertNil(submissions.takeWaiting(for: "lab"))
    }
}
#endif
