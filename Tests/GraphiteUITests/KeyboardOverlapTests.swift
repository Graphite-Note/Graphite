/**
 * File: KeyboardOverlapTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: How far a view along the bottom is lifted over a keyboard that SwiftUI left too little room for.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import XCTest
@testable import GraphiteUI

final class KeyboardOverlapTests: XCTestCase {
    /// The numbers of an iPhone with iOS 26.5: a keyboard from 539 down, after a note's keyboard with a bar of 52 points.
    func testAViewIsLiftedByWhatTheKeyboardCovers() {
        XCTAssertEqual(KeyboardOverlap.height(viewBottom: 591, keyboardTop: 539), 52)
    }

    func testAViewThatEndsAtOrOverTheKeyboardStays() {
        XCTAssertEqual(KeyboardOverlap.height(viewBottom: 539, keyboardTop: 539), 0)
        XCTAssertEqual(KeyboardOverlap.height(viewBottom: 487, keyboardTop: 539), 0)
        XCTAssertEqual(KeyboardOverlap.height(viewBottom: 840, keyboardTop: nil), 0, "No keyboard has shown yet.")
    }

    func testOnlyAKeyboardAlongTheScreensBottomTakesRoom() {
        let screen = CGRect(x: 0, y: 0, width: 1032, height: 1376)
        func standsBelow(_ frame: CGRect) -> Bool { KeyboardOverlap.isAlongTheBottom(keyboardFrame: frame, screenBounds: screen) }
        XCTAssertTrue(standsBelow(CGRect(x: 0, y: 960, width: 1032, height: 416)))
        XCTAssertFalse(standsBelow(CGRect(x: 0, y: 1376, width: 1032, height: 416)), "The keyboard is put away.")
        XCTAssertFalse(standsBelow(CGRect(x: 1032, y: 960, width: 1032, height: 416)), "It slid away sideways with its page.")
        XCTAssertFalse(standsBelow(CGRect(x: 40, y: 700, width: 320, height: 260)), "The small keyboard floats.")
        XCTAssertFalse(standsBelow(.zero), "An iPad reports no frame for a keyboard that floats.")
    }
}
