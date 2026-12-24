/**
 * File: PDFObjectChoiceTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The keyboard's choices among the objects of a PDF page, with plain values: the order Tab goes through
 *              them, where it ends, how far an arrow key moves one, when one is scrolled to, and where a new shape goes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import CoreGraphics
import XCTest
@testable import GraphiteCore

final class PDFObjectChoiceTests: XCTestCase {
    private func frame(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 50, height: 20) }

    func testObjectsAreReadFromTheTopDownAndFromTheLeftWhenAboutLevel() {
        // The second is 4 points higher than the first, to its right; the third lies lower, at the left.
        XCTAssertEqual(PDFObjectReadingOrder.positions(ofShownFrames: [frame(10, 104), frame(200, 100), frame(0, 300)]), [0, 1, 2])
        XCTAssertEqual(PDFObjectReadingOrder.positions(ofShownFrames: [frame(0, 300), frame(200, 100), frame(10, 120)]), [1, 2, 0])
        XCTAssertEqual(PDFObjectReadingOrder.positions(ofShownFrames: []), [])
    }

    func testObjectsInOnePlaceKeepTheirOrder() {
        XCTAssertEqual(PDFObjectReadingOrder.positions(ofShownFrames: [frame(10, 10), frame(10, 10), frame(10, 10)]), [0, 1, 2])
    }

    /// Each step of a staircase is about level with the next: compared two by two, no order would hold for all of them.
    func testAStaircaseOfObjectsIsReadInRowsFromItsTop() {
        let steps = (0..<6).map { step in frame(CGFloat(500 - step * 100), CGFloat(step * 6)) }
        // Rows begin at 0 and 12 and 24, each with the step 6 points below it, which lies further left.
        XCTAssertEqual(PDFObjectReadingOrder.positions(ofShownFrames: steps), [1, 0, 3, 2, 5, 4])
        let positions = PDFObjectReadingOrder.positions(ofShownFrames: steps.reversed())
        XCTAssertEqual(positions.map { position in steps.count - 1 - position }, [1, 0, 3, 2, 5, 4], "Whatever order they were placed in.")
    }

    func testTabGoesToTheNextObjectAndPastTheLastOneOn() {
        XCTAssertEqual(PDFObjectReadingOrder.position(after: nil, isBackward: false, count: 3), 0)
        XCTAssertEqual(PDFObjectReadingOrder.position(after: 0, isBackward: false, count: 3), 1)
        XCTAssertNil(PDFObjectReadingOrder.position(after: 2, isBackward: false, count: 3))
        XCTAssertEqual(PDFObjectReadingOrder.position(after: nil, isBackward: true, count: 3), 2)
        XCTAssertEqual(PDFObjectReadingOrder.position(after: 2, isBackward: true, count: 3), 1)
        XCTAssertNil(PDFObjectReadingOrder.position(after: 0, isBackward: true, count: 3))
        XCTAssertNil(PDFObjectReadingOrder.position(after: nil, isBackward: false, count: 0))
        XCTAssertNil(PDFObjectReadingOrder.position(after: nil, isBackward: true, count: 0))
    }

    func testAnObjectIsScrolledToOnlyWhenItIsNotWhollyShown() {
        let visibleArea = CGRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertFalse(PDFObjectReadingOrder.isOutOfView(CGRect(x: 10, y: 10, width: 50, height: 50), visibleArea: visibleArea))
        XCTAssertTrue(PDFObjectReadingOrder.isOutOfView(CGRect(x: 10, y: 280, width: 50, height: 50), visibleArea: visibleArea))
        XCTAssertTrue(PDFObjectReadingOrder.isOutOfView(CGRect(x: 10, y: 500, width: 50, height: 50), visibleArea: visibleArea))
        // Zoomed far in, it can never be shown whole: a part is enough, or each arrow key would scroll.
        XCTAssertFalse(PDFObjectReadingOrder.isOutOfView(CGRect(x: -200, y: 10, width: 900, height: 50), visibleArea: visibleArea))
        XCTAssertTrue(PDFObjectReadingOrder.isOutOfView(CGRect(x: 500, y: 10, width: 900, height: 50), visibleArea: visibleArea))
    }

    func testAnArrowKeyMovesByAPointOrByTenTheWayItPointsOnATurnedPage() {
        XCTAssertEqual(PDFObjectArrow.right.pageMove(isLargeStep: false, quarterTurnsClockwise: 0), CGVector(dx: 1, dy: 0))
        XCTAssertEqual(PDFObjectArrow.left.pageMove(isLargeStep: false, quarterTurnsClockwise: 0), CGVector(dx: -1, dy: 0))
        XCTAssertEqual(PDFObjectArrow.up.pageMove(isLargeStep: false, quarterTurnsClockwise: 0), CGVector(dx: 0, dy: 1), "A page's coordinates count up.")
        XCTAssertEqual(PDFObjectArrow.down.pageMove(isLargeStep: true, quarterTurnsClockwise: 0), CGVector(dx: 0, dy: -10))
        // Shown turned a quarter clockwise, the page's own upward side points right.
        XCTAssertEqual(PDFObjectArrow.right.pageMove(isLargeStep: false, quarterTurnsClockwise: 1), CGVector(dx: 0, dy: 1))
        XCTAssertEqual(PDFObjectArrow.right.pageMove(isLargeStep: true, quarterTurnsClockwise: 2), CGVector(dx: -10, dy: 0))
    }

    func testARoundingAtThePagesEdgeIsNoMove() {
        XCTAssertFalse(PDFObjectArrow.isMove(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100.0000001, y: 100)))
        XCTAssertTrue(PDFObjectArrow.isMove(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 101, y: 100)))
    }

    func testANewShapeIsCentredAndALineLiesLevelAsThePageIsShown() {
        let cropBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let center = CGPoint(x: 200, y: 300)
        let box = PDFNewShapePlace.ends(around: center, isLevel: false, cropBox: cropBox, quarterTurnsClockwise: 0)
        XCTAssertEqual(box.start, CGPoint(x: 140, y: 340))
        XCTAssertEqual(box.end, CGPoint(x: 260, y: 260))
        let line = PDFNewShapePlace.ends(around: center, isLevel: true, cropBox: cropBox, quarterTurnsClockwise: 0)
        XCTAssertEqual(line.start, CGPoint(x: 140, y: 300))
        XCTAssertEqual(line.end, CGPoint(x: 260, y: 300))
        let turnedLine = PDFNewShapePlace.ends(around: center, isLevel: true, cropBox: cropBox, quarterTurnsClockwise: 1)
        XCTAssertEqual(turnedLine.start, CGPoint(x: 200, y: 240), "On a page shown sideways the line is level on screen.")
        XCTAssertEqual(turnedLine.end, CGPoint(x: 200, y: 360))
    }

    func testANewShapeOnASmallPageTakesAtMostHalfOfIt() {
        let ends = PDFNewShapePlace.ends(around: CGPoint(x: 50, y: 30), isLevel: false, cropBox: CGRect(x: 0, y: 0, width: 100, height: 60),
                                         quarterTurnsClockwise: 0)
        XCTAssertEqual(ends.start, CGPoint(x: 25, y: 45))
        XCTAssertEqual(ends.end, CGPoint(x: 75, y: 15))
    }
}
