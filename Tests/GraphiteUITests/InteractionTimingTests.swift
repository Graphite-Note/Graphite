/**
 * File: InteractionTimingTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: How soon input is answered: a query's first letter, the pointer's moves, a palette's keys, a canvas click.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import SwiftUI
import XCTest
@testable import GraphiteUI

final class TypedQueryPauseTests: XCTestCase {
    func testTheFirstLetterIsLookedUpAtOnceAndFastTypingAtItsEnd() {
        var typing = TypedQueryPause(.milliseconds(180))
        XCTAssertEqual(typing.delayAfterChange(at: .seconds(5)), .zero, "Nothing was typed before: no wait.")
        XCTAssertEqual(typing.delayAfterChange(at: .milliseconds(5_100)), .milliseconds(180))
        XCTAssertEqual(typing.delayAfterChange(at: .milliseconds(5_200)), .milliseconds(180), "Still typing, though the first letter is long ago.")
        XCTAssertEqual(typing.delayAfterChange(at: .milliseconds(5_380)), .zero, "Typed after a rest as long as the pause.")
    }
}

final class PointerMoveThrottleTests: XCTestCase {
    func testAThousandMovesASecondAreLookedAtAFewDozenTimesAndTheLastPlaceAlways() {
        var throttle = PointerMoveThrottle()
        var lookedAt: [CGPoint] = []
        var waitEnd: TimeInterval?
        for millisecond in 0..<1_000 {
            let now = TimeInterval(millisecond) / 1_000
            if let end = waitEnd, now >= end {
                waitEnd = nil
                if let place = throttle.takeWaitingPlace() { lookedAt.append(place) }
            }
            let place = CGPoint(x: millisecond, y: 0)
            switch throttle.pointerMoved(to: place, timestamp: now) {
            case .handleNow: lookedAt.append(place)
            case .handleAfter(let delay): waitEnd = now + delay
            case .alreadyWaiting: break
            }
        }
        if waitEnd != nil, let place = throttle.takeWaitingPlace() { lookedAt.append(place) }
        XCTAssertLessThan(lookedAt.count, 35, "A thousand moves came in a second.")
        XCTAssertEqual(lookedAt.first, CGPoint(x: 0, y: 0), "The first is looked at as it comes.")
        XCTAssertEqual(lookedAt.last, CGPoint(x: 999, y: 0), "Where the pointer came to rest.")
    }

    func testAMoveWaitingWhenTheNoteIsTypedInIsNotLookedAt() {
        var throttle = PointerMoveThrottle()
        XCTAssertEqual(throttle.pointerMoved(to: .zero, timestamp: 1), .handleNow)
        XCTAssertNotEqual(throttle.pointerMoved(to: CGPoint(x: 1, y: 1), timestamp: 1.001), .handleNow)
        throttle.dropWaitingPlace()
        XCTAssertNil(throttle.takeWaitingPlace())
        XCTAssertEqual(throttle.pointerMoved(to: CGPoint(x: 2, y: 2), timestamp: 1.05), .handleNow)
    }

    func testAPointerThatLeftLooksAtNothingMore() {
        var throttle = PointerMoveThrottle()
        XCTAssertEqual(throttle.pointerMoved(to: .zero, timestamp: 1), .handleNow)
        guard case .handleAfter = throttle.pointerMoved(to: CGPoint(x: 1, y: 1), timestamp: 1.001) else { return XCTFail("The second move waits.") }
        throttle.pointerLeft()
        XCTAssertNil(throttle.takeWaitingPlace())
        XCTAssertEqual(throttle.pointerMoved(to: .zero, timestamp: 1.06), .handleNow, "Coming back is answered at once.")
    }
}

final class PaletteKeyMoveTests: XCTestCase {
    func testArrowsAndControlLettersMoveARowAndStopAtTheEnds() throws {
        let down = try XCTUnwrap(PaletteKeyMove(key: .downArrow, modifiers: [.numericPad]))
        let up = try XCTUnwrap(PaletteKeyMove(key: .upArrow, modifiers: []))
        XCTAssertEqual(PaletteKeyMove(key: "n", modifiers: .control), down)
        XCTAssertEqual(PaletteKeyMove(key: "p", modifiers: .control), up)
        XCTAssertEqual(down.selection(from: 0, rowCount: 3, isDrawnReversed: false), 1)
        XCTAssertEqual(down.selection(from: 2, rowCount: 3, isDrawnReversed: false), 2, "The last row does not lead back to the first.")
        XCTAssertEqual(up.selection(from: 0, rowCount: 3, isDrawnReversed: false), 0)
    }

    func testHomeAndEndGoToTheRowsDrawnFirstAndLast() throws {
        let top = try XCTUnwrap(PaletteKeyMove(key: .home, modifiers: [])), bottom = try XCTUnwrap(PaletteKeyMove(key: .end, modifiers: []))
        XCTAssertEqual(top.selection(from: 1, rowCount: 4, isDrawnReversed: false), 0)
        XCTAssertEqual(bottom.selection(from: 1, rowCount: 4, isDrawnReversed: false), 3)
        XCTAssertEqual(top.selection(from: 1, rowCount: 4, isDrawnReversed: true), 3, "A phone draws the best match at the bottom.")
    }

    func testPageUpAndPageDownPassAPageOfRowsAndStopAtTheEnds() throws {
        let down = try XCTUnwrap(PaletteKeyMove(key: .pageDown, modifiers: [])), up = try XCTUnwrap(PaletteKeyMove(key: .pageUp, modifiers: []))
        let page = PaletteKeyMove.rowsPerPage
        XCTAssertEqual(down.selection(from: 1, rowCount: 30, isDrawnReversed: false), 1 + page)
        XCTAssertEqual(up.selection(from: 1 + page, rowCount: 30, isDrawnReversed: false), 1)
        XCTAssertEqual(down.selection(from: 28, rowCount: 30, isDrawnReversed: false), 29)
        XCTAssertEqual(up.selection(from: 2, rowCount: 30, isDrawnReversed: false), 0)
        XCTAssertEqual(up.selection(from: 0, rowCount: 30, isDrawnReversed: true), page, "A phone draws the best match at the bottom.")
    }

    func testTypedLettersAndShortcutsAreLeftToTheField() {
        XCTAssertNil(PaletteKeyMove(key: "n", modifiers: []))
        XCTAssertNil(PaletteKeyMove(key: "n", modifiers: [.control, .command]))
        XCTAssertNil(PaletteKeyMove(key: .downArrow, modifiers: .option))
    }
}

#if os(macOS)
@MainActor
final class MacMotionTests: XCTestCase {
    func testAKeyOrAMenuChangesTheWindowWithoutMotion() {
        for role in [MotionRole.control, .surface, .thrown] { XCTAssertNil(GraphiteMotion.commandAnimation(for: role)) }
    }
}
#endif
