/**
 * File: ReadingPlaceLeftTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The way back to the text the reading view was left at, step by step.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import CoreGraphics
import XCTest
@testable import GraphiteUI

final class ReadingPlaceLeftTests: XCTestCase {
    /// A block 400 points high whose first 100 points were scrolled out of sight.
    private let place = ReadingPlaceLeft(blockIdentifier: "block", distanceBelowTop: -100, blockHeight: 400)

    private func step(_ comeback: inout ReadingReturn, blockAt top: CGFloat?, height: CGFloat = 400, offset: CGFloat = 5_000,
                      end: CGFloat = 9_000) -> ReadingReturn.Step {
        comeback.nextStep(blockFrame: top.map { top in CGRect(x: 0, y: top, width: 300, height: height) }, visibleTop: 60, verticalOffset: offset,
                          maximumVerticalOffset: end, viewHeight: 800)
    }

    func testABlockNotMadeYetIsAskedForWhereItStood() {
        var comeback = ReadingReturn(place: place)
        guard case .showBlock(let anchor) = step(&comeback, blockAt: nil) else { return XCTFail("The stack is asked for the block.") }
        // An anchor lines up the block's point at that part of its height with the view's: 0.25 below zero of 400 and of 800.
        XCTAssertEqual(anchor.y * 800 - anchor.y * 400, -100, accuracy: 0.001)
    }

    func testABlockAsTallAsTheViewIsShownAtItsTop() {
        XCTAssertEqual(ReadingPlaceLeft(blockIdentifier: "block", distanceBelowTop: -100, blockHeight: 800).anchor(inViewWithHeight: 800), .top)
    }

    func testTheViewScrollsByWhatTheBlockIsOffAndArrivesOnce() {
        var comeback = ReadingReturn(place: place)
        XCTAssertEqual(step(&comeback, blockAt: 260), .scroll(to: 5_300))
        XCTAssertEqual(step(&comeback, blockAt: -40.2), .arrived, "Less than half a point off is there.")
    }

    func testInAnotherWidthAsLargeAPartOfTheBlockStaysOutOfSight() {
        var comeback = ReadingReturn(place: place)
        XCTAssertEqual(step(&comeback, blockAt: -140, height: 800), .arrived, "A quarter of 800 points is above the top.")
    }

    func testRoomAboveABlockIsKeptAsItWas() {
        let place = ReadingPlaceLeft(blockIdentifier: "block", distanceBelowTop: 14, blockHeight: 400)
        XCTAssertEqual(place.scrollDistance(toBlockAt: CGRect(x: 0, y: 74, width: 300, height: 900), visibleTop: 60), 0)
    }

    func testTheEndOfTheNoteIsAsFarAsItGoes() {
        var comeback = ReadingReturn(place: place)
        XCTAssertEqual(step(&comeback, blockAt: 400, offset: 9_000), .arrived)
    }

    func testANoteThatKeepsChangingIsNotFollowedForEver() {
        var comeback = ReadingReturn(place: place)
        for _ in 0..<ReadingReturn.mostSteps { XCTAssertNotEqual(step(&comeback, blockAt: 260), .arrived) }
        XCTAssertEqual(step(&comeback, blockAt: 260), .arrived)
    }

    @MainActor
    func testAPlaceWhoseBlockIsGoneStartsNoWayBack() {
        let position = ReadingPosition()
        XCTAssertFalse(position.beginComeback(showing: ["block"]), "Nothing was left.")
        XCTAssertNil(position.nextStepBack(verticalOffset: 0, maximumVerticalOffset: 0, viewHeight: 800))
    }
}
