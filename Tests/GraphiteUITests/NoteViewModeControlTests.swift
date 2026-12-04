/**
 * File: NoteViewModeControlTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The three-way view control of the iPhone and the iPad: its three choices, their order and names, where
 *              it is shown, and the pill that moves at touch-down before the note's view changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

final class NoteViewModeControlTests: XCTestCase {
    func testSegmentsAreReadingLivePreviewAndSourceInObsidiansOrder() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.mode), [.reading, .livePreview, .source])
    }

    func testSegmentsUseTheBookTheEyeAndTheCodeSymbol() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.symbolName), ["book", "eye", "chevron.left.forwardslash.chevron.right"])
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

    func testEachSegmentIsAtLeastAFingerTipWide() {
        XCTAssertGreaterThanOrEqual(NoteViewModeControl.segmentSize, 44)
    }

    func testOnAPhoneTheThreeWayControlIsShownInACompactWidthOnly() {
        XCTAssertTrue(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: .compact, toolbar: .iPad))
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: .regular, toolbar: .iPad),
                       "A phone held sideways at a regular width keeps the Write toggle.")
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: nil, toolbar: .iPad))
    }

    func testAnIPadShowsTheThreeWayControlAtEveryWidth() {
        for sizeClass in [UserInterfaceSizeClass.compact, .regular, nil] {
            XCTAssertTrue(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: false, horizontalSizeClass: sizeClass, toolbar: .iPad),
                          "An iPad window of size class \(String(describing: sizeClass)) shows the three views.")
        }
    }

    func testTheMacKeepsTheWriteToggle() {
        for sizeClass in [UserInterfaceSizeClass.compact, .regular, nil] {
            XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: false, horizontalSizeClass: sizeClass, toolbar: .mac))
        }
        #if os(macOS)
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: false, horizontalSizeClass: .regular),
                       "This platform's own toolbar is the Mac's.")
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
