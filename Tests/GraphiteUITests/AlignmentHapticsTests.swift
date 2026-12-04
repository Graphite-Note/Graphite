/**
 * File: AlignmentHapticsTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Snaps felt in the Apple Pencil Pro: a turn reaching a quarter and a card lining up are felt once as
 *              they happen, through the canvas feedback on an iPad and the tick a phone always had.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
import CoreGraphics
import GraphiteCore
@testable import GraphiteUI

final class AlignmentHapticsTests: XCTestCase {
    func testTheIPadPlaysSnapsAndShapesThroughTheCanvasFeedbackAndThePhoneKeepsItsTick() {
        XCTAssertEqual(HapticMoment.alignment.feedbackKind(onPhone: false), .canvasAlignment, "Felt in the Apple Pencil Pro.")
        XCTAssertEqual(HapticMoment.alignment.feedbackKind(onPhone: true), .selectionTick, "The phone's quarter-turn tick, as before.")
        XCTAssertEqual(HapticMoment.shapeRecognized.feedbackKind(onPhone: false), .canvasPathCompleted)
        XCTAssertEqual(HapticMoment.shapeRecognized.feedbackKind(onPhone: true), .canvasPathCompleted, "As the shape tool always played.")
        // The other moments are as they were on both.
        for onPhone in [false, true] {
            XCTAssertEqual(HapticMoment.commit.feedbackKind(onPhone: onPhone), .lightImpact)
            XCTAssertEqual(HapticMoment.snap.feedbackKind(onPhone: onPhone), .rigidImpact)
            XCTAssertEqual(HapticMoment.selection.feedbackKind(onPhone: onPhone), .selectionTick)
            XCTAssertEqual(HapticMoment.warning.feedbackKind(onPhone: onPhone), .warning)
        }
    }

    func testAQuarterTurnIsFeltOnceAsItIsReachedAndAgainAfterLeavingIt() {
        let degree = Double.pi / 180
        var feel = AlignmentSnapFeel<Bool>(startingAt: PictureRotation.isNearQuarterTurn(20 * degree) ? true : nil)
        var feltAt: [Int] = []
        for degrees in [20, 15, 8, 4, 2, 0, -3, -8, 30, 80, 88, 90, 92, 120] {
            if feel.reach(PictureRotation.isNearQuarterTurn(Double(degrees) * degree) ? true : nil) { feltAt.append(degrees) }
        }
        XCTAssertEqual(feltAt, [4, 88], "Once entering the snap at 0°, once entering it at 90°, never while held there.")
    }

    func testATurnThatBeginsStraightIsNotFeltUntilItLeavesAndComesBack() {
        var feel = AlignmentSnapFeel<Bool>(startingAt: true)
        XCTAssertFalse(feel.reach(true), "Already straight when the drag began.")
        XCTAssertFalse(feel.reach(nil))
        XCTAssertTrue(feel.reach(true))
    }

    func testACardIsFeltEachTimeItLinesUpWithANewGuide() {
        var feel = AlignmentSnapFeel<CanvasSnapGuides>()
        XCTAssertFalse(feel.reach(nil))
        XCTAssertTrue(feel.reach(CanvasSnapGuides(vertical: 100, horizontal: nil)), "Its left edge meets another card's.")
        XCTAssertFalse(feel.reach(CanvasSnapGuides(vertical: 100, horizontal: nil)), "Held on that line.")
        XCTAssertTrue(feel.reach(CanvasSnapGuides(vertical: 100, horizontal: 240)), "And now its top too.")
        XCTAssertFalse(feel.reach(nil))
        XCTAssertTrue(feel.reach(CanvasSnapGuides(vertical: 100, horizontal: nil)))
    }
}
