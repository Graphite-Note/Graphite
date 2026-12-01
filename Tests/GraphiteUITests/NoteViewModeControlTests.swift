/**
 * File: NoteViewModeControlTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The phone's three-way view control: its three choices, their order and names, and where it is shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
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

    func testThreeWayControlIsShownOnAPhoneInACompactWidthOnly() {
        XCTAssertTrue(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: .compact))
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: .regular))
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: true, horizontalSizeClass: nil))
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: false, horizontalSizeClass: .compact))
        XCTAssertFalse(NoteViewModeControlPlacement.showsThreeWayControl(isPhone: false, horizontalSizeClass: .regular))
    }
}
