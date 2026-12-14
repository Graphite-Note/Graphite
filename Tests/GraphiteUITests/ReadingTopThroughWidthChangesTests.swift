/**
 * File: ReadingTopThroughWidthChangesTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A change of the reading view's width at the top of a note keeps its top in view: showing the Mac's
 *              inspector scrolled the note's title out of sight.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 15/12/2026
 */

import XCTest
@testable import GraphiteUI

@MainActor
final class ReadingTopThroughWidthChangesTests: XCTestCase {
    func testANarrowerViewAtTheTopHoldsTheTop() {
        XCTAssertTrue(ReadingWidthAndOffset.widthChangeStartsAtTop(from: .init(width: 900, verticalOffset: 0), to: .init(width: 640, verticalOffset: 0)))
        XCTAssertTrue(ReadingWidthAndOffset.widthChangeStartsAtTop(from: .init(width: 900, verticalOffset: 0), to: .init(width: 640, verticalOffset: 90)),
                      "the scroll view's own move in the same pass is taken back")
    }

    func testAViewScrolledDownTheNoteKeepsItsPlace() {
        XCTAssertFalse(ReadingWidthAndOffset.widthChangeStartsAtTop(from: .init(width: 900, verticalOffset: 400), to: .init(width: 640, verticalOffset: 430)))
    }

    func testAScrollWithoutAChangeOfWidthIsNotHeld() {
        XCTAssertFalse(ReadingWidthAndOffset.widthChangeStartsAtTop(from: .init(width: 900, verticalOffset: 0), to: .init(width: 900, verticalOffset: 60)))
    }

    func testTheHoldLastsUntilTheViewSettlesAtTheTop() {
        let narrower = ReadingWidthAndOffset(width: 640, verticalOffset: 90)
        XCTAssertTrue(ReadingWidthAndOffset.holdsTop(from: .init(width: 640, verticalOffset: 0), to: narrower, wasHolding: true),
                      "a move after the width settled is still taken back")
        XCTAssertFalse(ReadingWidthAndOffset.holdsTop(from: narrower, to: .init(width: 640, verticalOffset: 0), wasHolding: true))
        XCTAssertFalse(ReadingWidthAndOffset.holdsTop(from: .init(width: 640, verticalOffset: 0), to: .init(width: 640, verticalOffset: 500), wasHolding: false),
                       "a scroll to a heading after the hold ended is kept")
    }

    func testTheHoldTakesTheViewBackOnlyWhileEnabledAndNotPausedOrScrolledByHand() {
        let hold = ReadingTopHold()
        XCTAssertFalse(hold.follow(.init(width: 900, verticalOffset: 0), isEnabled: true), "the first pass has nothing to compare")
        XCTAssertTrue(hold.follow(.init(width: 640, verticalOffset: 90), isEnabled: true), "the inspector opened at the top")
        XCTAssertFalse(hold.follow(.init(width: 640, verticalOffset: 0), isEnabled: true), "back at the top, the hold ends")
        XCTAssertFalse(hold.follow(.init(width: 640, verticalOffset: 500), isEnabled: true), "a later scroll is kept")

        let placing = ReadingTopHold()
        _ = placing.follow(.init(width: 900, verticalOffset: 0), isEnabled: true)
        placing.isPaused = true
        XCTAssertFalse(placing.follow(.init(width: 880, verticalOffset: 26_000), isEnabled: true), "the scroll to the start is kept")
        placing.isPaused = false
        XCTAssertFalse(placing.follow(.init(width: 880, verticalOffset: 26_000), isEnabled: true))

        let byHand = ReadingTopHold()
        _ = byHand.follow(.init(width: 900, verticalOffset: 0), isEnabled: true)
        XCTAssertTrue(byHand.follow(.init(width: 640, verticalOffset: 40), isEnabled: true))
        XCTAssertFalse(byHand.follow(.init(width: 640, verticalOffset: 80), isEnabled: true, handScrollCount: 1), "the person scrolled")
        XCTAssertFalse(byHand.follow(.init(width: 600, verticalOffset: 0), isEnabled: false, handScrollCount: 1), "nothing is held while the view places a position")
    }
}
