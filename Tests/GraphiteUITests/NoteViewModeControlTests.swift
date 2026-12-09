/**
 * File: NoteViewModeControlTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The three-way view control of every platform: its three choices, their order and names, its size on
 *              the Mac and elsewhere, and the pill that moves at touch-down before the note's view changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 09/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

final class NoteViewModeControlTests: XCTestCase {
    func testSegmentsAreReadingLivePreviewAndSourceInObsidiansOrder() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.mode), [.reading, .livePreview, .source])
    }

    func testSegmentsUseTheBookTheEyeAndTheCodeSymbol() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.symbolName), ["book", "long.text.page.and.pencil", "chevron.left.forwardslash.chevron.right"])
    }

    func testSegmentsAreNamedForVoiceOver() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.title), ["Reading", "Live Preview", "Source"])
    }

    func testEveryViewModeHasItsOwnSegment() {
        for mode in NoteViewMode.allCases {
            XCTAssertEqual(NoteViewModeSegment.segment(for: mode).mode, mode)
        }
        XCTAssertEqual(Set(NoteViewModeSegment.all.map(\.id)).count, NoteViewMode.allCases.count)
    }

    func testEachSegmentIsAtLeastAFingerTipWideOrAMacToolbarButtonHigh() {
        #if os(macOS)
        XCTAssertGreaterThanOrEqual(NoteViewModeControl.segmentSize, 28, "The Mac's toolbar buttons are 28 points high.")
        XCTAssertLessThan(NoteViewModeControl.segmentSize, 44, "No touch-sized targets in the Mac's toolbar.")
        #else
        XCTAssertGreaterThanOrEqual(NoteViewModeControl.segmentSize, 44)
        #endif
    }

    // MARK: Touch-down

    func testThePillMovesAtTouchDownBeforeTheNotesViewChanges() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .source, isPressed: true)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source, "The pill marks the segment under the finger at once.")
        touch.choose(.source)
        touch.pressChanged(on: .source, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source, "Lifted, the pill stays while the note switches.")
        touch.noteViewModeChanged()
        XCTAssertEqual(touch.displayedMode(currentMode: .source), .source)
    }

    func testAFingerSlidingOffASegmentTakesThePillBack() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .livePreview, isPressed: true)
        touch.pressChanged(on: .livePreview, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .reading)
        XCTAssertEqual(touch, NoteViewModeControlTouch(), "Nothing is left pending.")
    }

    func testTheLiftOfAnotherSegmentDoesNotTakeThePillFromTheOneUnderTheFinger() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .source, isPressed: true)
        touch.pressChanged(on: .livePreview, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source)
    }

    func testAViewChangedAnotherWayWhileAChoiceWaitsIsWhatThePillShows() {
        var touch = NoteViewModeControlTouch()
        touch.choose(.source)
        touch.noteViewModeChanged()
        XCTAssertEqual(touch.displayedMode(currentMode: .livePreview), .livePreview)
    }
}
