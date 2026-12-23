/**
 * File: ScreenAwakeHoldsTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The screen stays on while at least one presentation shows and goes back to the setting it had after the
 *              last one, whichever ends first and however often an end is told.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteUI

@MainActor
final class ScreenAwakeHoldsTests: XCTestCase {
    private var isAwake = false
    private lazy var holds = ScreenAwakeHolds(isAwake: { [unowned self] in isAwake }, setAwake: { [unowned self] awake in isAwake = awake })
    private let firstPresentation = NSObject()
    private let secondPresentation = NSObject()

    func testTheScreenStaysOnUntilTheLastOfTwoPresentationsEnds() {
        holds.setHeld(true, by: firstPresentation)
        XCTAssertTrue(isAwake)
        holds.setHeld(true, by: secondPresentation)
        holds.setHeld(false, by: firstPresentation)
        XCTAssertTrue(isAwake, "The second one still shows.")
        holds.setHeld(false, by: secondPresentation)
        XCTAssertFalse(isAwake, "The screen goes dark by itself again.")
    }

    /// A closed window goes to the background, is disconnected and loses its views: its end is told three times.
    func testAnEndToldMoreThanOnceEndsOnlyItsOwnPresentation() {
        holds.setHeld(true, by: firstPresentation)
        holds.setHeld(true, by: firstPresentation)
        holds.setHeld(true, by: secondPresentation)
        for _ in 0..<3 { holds.setHeld(false, by: firstPresentation) }
        XCTAssertTrue(isAwake)
        holds.setHeld(false, by: secondPresentation)
        XCTAssertFalse(isAwake)
    }

    func testAPresentationBackFromTheBackgroundKeepsTheScreenOnAgain() {
        holds.setHeld(true, by: firstPresentation)
        holds.setHeld(false, by: firstPresentation)
        XCTAssertFalse(isAwake)
        holds.setHeld(true, by: firstPresentation)
        XCTAssertTrue(isAwake)
        holds.setHeld(false, by: firstPresentation)
        XCTAssertFalse(isAwake)
    }

    func testAScreenKeptOnBeforeThePresentationStaysOnAfterIt() {
        isAwake = true
        holds.setHeld(false, by: firstPresentation)
        XCTAssertTrue(isAwake, "Nothing was held: nothing is given back.")
        holds.setHeld(true, by: firstPresentation)
        holds.setHeld(false, by: firstPresentation)
        XCTAssertTrue(isAwake)
    }
}
