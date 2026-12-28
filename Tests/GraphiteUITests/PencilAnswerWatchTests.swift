/**
 * File: PencilAnswerWatchTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: When the lines of Apple Pencil that began no stroke have a PDF's page put right.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
import XCTest
@testable import GraphiteUI

final class PencilAnswerWatchTests: XCTestCase {
    func testTwoLinesWithoutAStrokeResetThePageAndAThirdBuildsItsViewAgain() {
        var lines = UnansweredPencilLineCount()
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 100), .leave, "One may be a gesture of the system's.")
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 101), .resetRecognizers)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 102), .buildViewAgain)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 103), .leave, "The new view starts the count again.")
    }

    func testAStrokeStartsTheCountAgain() {
        var lines = UnansweredPencilLineCount()
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 100), .leave)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: true, at: 101), .leave)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 102), .leave)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 103), .resetRecognizers)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: true, at: 104), .leave, "The reset helped.")
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 105), .leave)
    }

    func testTapsAndLinesFarApartDoNotCount() {
        var lines = UnansweredPencilLineCount()
        for time in stride(from: 100.0, to: 110, by: 1) {
            XCTAssertEqual(lines.add(movement: 4, beganStroke: false, at: time), .leave, "A tap may rightly draw nothing.")
        }
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 200), .leave)
        XCTAssertEqual(lines.add(movement: 40, beganStroke: false, at: 200 + UnansweredPencilLineCount.windowSeconds + 1), .leave)
    }
}
