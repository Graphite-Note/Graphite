/**
 * File: PictureCaretPlaceTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Where a tap around a line's pictures puts the cursor: the nearest picture and its side, and the place in
 *              the note's text for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import CoreGraphics
import XCTest
@testable import GraphiteCore

final class PictureCaretPlaceTests: XCTestCase {
    /// Two by two pictures of 100 points, 4 points apart, as the phone's grid of three leaves its last place empty.
    private let grid = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 104, y: 0, width: 100, height: 100),
                        CGRect(x: 0, y: 104, width: 100, height: 100)]

    private func place(_ x: CGFloat, _ y: CGFloat, runsFromRightToLeft: Bool = false) -> PictureCaretPlace? {
        PictureCaretPlace(nearest: CGPoint(x: x, y: y), pictureFrames: grid, runsFromRightToLeft: runsFromRightToLeft)
    }

    func testATapNamesTheNearestPictureAndItsSide() {
        XCTAssertEqual(place(101, 50), PictureCaretPlace(pictureIndex: 0, side: .after))
        XCTAssertEqual(place(103, 50), PictureCaretPlace(pictureIndex: 1, side: .before))
        XCTAssertEqual(place(160, 160), PictureCaretPlace(pictureIndex: 2, side: .after), "The empty place after the last picture.")
        XCTAssertEqual(place(300, 50), PictureCaretPlace(pictureIndex: 1, side: .after))
        XCTAssertEqual(place(50, -3), PictureCaretPlace(pictureIndex: 0, side: .above))
        XCTAssertEqual(place(50, 207), PictureCaretPlace(pictureIndex: 2, side: .below))
    }

    /// Under the empty end of the last row the nearest picture can be one of the row before it.
    func testHigherOrLowerThanEveryPictureIsAboveOrBelowThemAll() {
        XCTAssertEqual(place(200, 210), PictureCaretPlace(pictureIndex: 2, side: .below))
        XCTAssertEqual(place(400, 210), PictureCaretPlace(pictureIndex: 2, side: .below))
        XCTAssertEqual(place(400, 900), PictureCaretPlace(pictureIndex: 2, side: .below))
        XCTAssertEqual(place(400, -3), PictureCaretPlace(pictureIndex: 1, side: .above))
    }

    func testATapAtAPicturesOwnEdgeCountsForThatEdge() {
        XCTAssertEqual(place(95, 50), PictureCaretPlace(pictureIndex: 0, side: .after))
        XCTAssertEqual(place(4, 50), PictureCaretPlace(pictureIndex: 0, side: .before))
        XCTAssertEqual(place(50, 5), PictureCaretPlace(pictureIndex: 0, side: .above))
    }

    func testBetweenTwoRowsIsBetweenTwoPicturesOfTheLine() {
        XCTAssertEqual(place(50, 101), PictureCaretPlace(pictureIndex: 0, side: .after))
        XCTAssertEqual(place(50, 103), PictureCaretPlace(pictureIndex: 2, side: .before))
    }

    func testANoteLaidOutFromTheRightHasItsSidesTheOtherWayRound() {
        XCTAssertEqual(place(300, 50, runsFromRightToLeft: true), PictureCaretPlace(pictureIndex: 1, side: .before))
        XCTAssertEqual(place(-5, 50, runsFromRightToLeft: true), PictureCaretPlace(pictureIndex: 0, side: .after))
    }

    func testALineWithoutPicturesHasNoPlace() {
        XCTAssertNil(PictureCaretPlace(nearest: .zero, pictureFrames: []))
    }

    /// The note with `¦` where the cursor goes for a tap on `side` of the picture at `index` of the line starting at `line`.
    private func cursor(_ side: PictureCaretPlace.Side, ofPicture index: Int = 0, onLineOf line: String, in note: String) -> String {
        let text = note as NSString
        let location = PictureCaretPlace(pictureIndex: index, side: side).caretLocation(onLineAt: text.range(of: line).location, in: text)
        return text.replacingCharacters(in: NSRange(location: location, length: 0), with: "¦")
    }

    func testBesideAPictureTheCursorTouchesItsEmbed() {
        let row = "A\n\n![[a.png|100]] ![[b.png|100]]\n\nB"
        XCTAssertEqual(cursor(.after, onLineOf: "![[a", in: row), "A\n\n![[a.png|100]]¦ ![[b.png|100]]\n\nB")
        XCTAssertEqual(cursor(.before, ofPicture: 1, onLineOf: "![[a", in: row), "A\n\n![[a.png|100]] ¦![[b.png|100]]\n\nB")
        XCTAssertEqual(cursor(.after, ofPicture: 1, onLineOf: "![[a", in: row), "A\n\n![[a.png|100]] ![[b.png|100]]¦\n\nB")
        XCTAssertEqual(cursor(.before, onLineOf: "- ![[a", in: "- ![[a.png]]"), "- ¦![[a.png]]")
        XCTAssertEqual(cursor(.after, onLineOf: "[![[a", in: "[![[a.png]]](https://example.com)"), "[![[a.png]]](https://example.com)¦",
                "Outside the link the picture is in.")
    }

    func testAboveAndBelowTakeTheEmptyLineThere() {
        let note = "A\n\n![[a.png]]\n\n![[b.png]]\n![[c.png]]\nB"
        XCTAssertEqual(cursor(.above, onLineOf: "![[a", in: note), "A\n¦\n![[a.png]]\n\n![[b.png]]\n![[c.png]]\nB")
        XCTAssertEqual(cursor(.below, onLineOf: "![[a", in: note), "A\n\n![[a.png]]\n¦\n![[b.png]]\n![[c.png]]\nB")
        XCTAssertEqual(cursor(.below, onLineOf: "![[b", in: note), "A\n\n![[a.png]]\n\n![[b.png]]¦\n![[c.png]]\nB", "No empty line: right after the picture.")
        XCTAssertEqual(cursor(.above, onLineOf: "![[c", in: note), "A\n\n![[a.png]]\n\n![[b.png]]\n¦![[c.png]]\nB")
    }

    func testANotesFirstAndLastLinesHaveNoLineBesideThem() {
        XCTAssertEqual(cursor(.above, onLineOf: "![[a", in: "![[a.png]]"), "¦![[a.png]]")
        XCTAssertEqual(cursor(.below, onLineOf: "![[a", in: "![[a.png]]"), "![[a.png]]¦")
        XCTAssertEqual(cursor(.below, onLineOf: "![[a", in: "![[a.png]]\n"), "![[a.png]]\n¦")
        XCTAssertEqual(cursor(.below, onLineOf: "![[a", in: "![[a.png]]\r\n\r\nB"), "![[a.png]]\r\n¦\r\nB")
    }

    func testAPictureNoLongerOnTheLineGivesTheLinesEnd() {
        XCTAssertEqual(cursor(.after, ofPicture: 3, onLineOf: "![[a", in: "![[a.png]]\nB"), "![[a.png]]¦\nB")
    }
}
