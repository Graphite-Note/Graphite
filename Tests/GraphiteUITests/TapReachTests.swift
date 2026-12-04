/**
 * File: TapReachTests.swift
 * -------------------------
 * Layer: Tests
 * Description: Which touch gets the larger tap areas of a note: every touch on a phone, a finger on an iPad, never a Pencil or
 *              a pointer.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
@testable import GraphiteUI

/// The reach of a tap (`PhoneTapTargets`) follows the kind of touch, not the device: a fingertip is as large on an iPad as on
/// an iPhone, and the Pencil and a pointer name a point exactly.
final class TapReachTests: XCTestCase {
    func testAFingerOnAnIPadGetsThePhonesReach() {
        XCTAssertTrue(TapReach.usesFingertipAreas(for: .finger, isPhone: false))
    }

    func testAPencilAndAPointerOnAnIPadKeepTheExactTarget() {
        XCTAssertFalse(TapReach.usesFingertipAreas(for: .pencil, isPhone: false))
        XCTAssertFalse(TapReach.usesFingertipAreas(for: .pointer, isPhone: false))
    }

    func testATapWithNoKnownTouchOnAnIPadKeepsTheExactTarget() {
        XCTAssertFalse(TapReach.usesFingertipAreas(for: nil, isPhone: false), "A tap made by a keyboard or by VoiceOver names its target.")
    }

    func testEveryTapOnAPhoneKeepsTheReachItAlwaysHad() {
        for input in [TapInput.finger, .pencil, .pointer] {
            XCTAssertTrue(TapReach.usesFingertipAreas(for: input, isPhone: true), "\(input)")
        }
        XCTAssertTrue(TapReach.usesFingertipAreas(for: nil, isPhone: true))
    }

    func testReadingViewsCheckboxTakesTheFingertipAreaOnATouchScreenAndNotOnTheMac() {
        XCTAssertTrue(TapReach.readingViewUsesFingertipAreas(hasTouchScreen: true))
        XCTAssertFalse(TapReach.readingViewUsesFingertipAreas(hasTouchScreen: false))
    }

    func testTheMacsNoteViewHasNoTouchScreen() {
        XCTAssertFalse(TapReach.deviceHasTouchScreen, "The package's tests run on the Mac.")
    }
}
