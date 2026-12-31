/**
 * File: EditorMotionGeometryTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Where things go while the note editor moves them: a fold's slide, a heading jump's glide, the rows or
 *              columns that make room for a dragged one, and a code block's box cut into its lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
@testable import GraphiteUI

final class EditorMotionGeometryTests: XCTestCase {
    // MARK: A fold's slide

    func testFoldingMovesWhatFollowsUpToTheFoldedLine() throws {
        let plan = FoldSlidePlan(isFolding: true, height: 800, headerBottomBefore: 100, headerBottomAfter: 100,
                                 followingTopBefore: 300, followingTopAfter: 100)
        XCTAssertEqual(plan.top, 100, "The folded line and what is above it show the note itself.")
        XCTAssertEqual(plan.slices, [
            FoldSlidePlan.Slice(picture: .beforeTheFold, top: 100, bottom: 300, startOffset: 0, endOffset: 0, endOpacity: 0),
            FoldSlidePlan.Slice(picture: .afterTheFold, top: 100, bottom: 800, startOffset: 200, endOffset: 0),
        ])
    }

    /// At the end of a note an unfold can scroll the page: the old page leaves at the top as the new one comes up, or an
    /// empty band shows above it.
    func testAnUnfoldThatScrollsThePageLeavesNoRoomAboveIt() {
        let plan = FoldSlidePlan(isFolding: false, height: 800, headerBottomBefore: 600, headerBottomAfter: 400,
                                 followingTopBefore: 800, followingTopAfter: 800)
        XCTAssertEqual(plan.top, 0)
        XCTAssertEqual(Array(plan.slices.suffix(2)), [
            FoldSlidePlan.Slice(picture: .beforeTheFold, top: 0, bottom: 600, startOffset: 0, endOffset: -200),
            FoldSlidePlan.Slice(picture: .afterTheFold, top: 0, bottom: 400, startOffset: 200, endOffset: 0)
        ])
    }

    func testUnfoldingMovesWhatFollowsDownFromTheLine() {
        let plan = FoldSlidePlan(isFolding: false, height: 800, headerBottomBefore: 100, headerBottomAfter: 100,
                                 followingTopBefore: 100, followingTopAfter: 1400)
        XCTAssertEqual(plan.slices, [
            FoldSlidePlan.Slice(picture: .afterTheFold, top: 100, bottom: 800, startOffset: 0, endOffset: 0, startOpacity: 0),
            FoldSlidePlan.Slice(picture: .beforeTheFold, top: 100, bottom: 800, startOffset: 0, endOffset: 700),
        ], "A section longer than the screen pushes what follows out at the bottom.")
    }

    func testAPageThatHadToScrollMovesTheFoldedLineToo() {
        let plan = FoldSlidePlan(isFolding: true, height: 800, headerBottomBefore: 100, headerBottomAfter: 400,
                                 followingTopBefore: 700, followingTopAfter: 400)
        XCTAssertEqual(plan.top, 0)
        XCTAssertEqual(plan.slices.last, FoldSlidePlan.Slice(picture: .afterTheFold, top: 0, bottom: 400, startOffset: -300, endOffset: 0))
    }

    // MARK: A heading jump's glide

    func testAJumpGlidesOnlyInANoteAlreadyOnScreen() {
        var glide = HeadingJumpGlide()
        XCTAssertFalse(glide.allowsGlide(atUptime: 10), "Not on screen yet.")
        glide.noteCameOnScreen(atUptime: 10)
        XCTAssertFalse(glide.allowsGlide(atUptime: 10.1), "A note opened at a heading is there at once.")
        XCTAssertTrue(glide.allowsGlide(atUptime: 11))
        glide.begin(atUptime: 11)
        XCTAssertTrue(glide.isUnderWay(atUptime: 11.1))
        XCTAssertFalse(glide.isUnderWay(atUptime: 12), "A glide whose end is never told does not last.")
        glide.begin(atUptime: 12)
        glide.end()
        XCTAssertFalse(glide.isUnderWay(atUptime: 12.1))
    }

    func testAFarJumpGlidesOnlyTheLastScreen() {
        XCTAssertNil(HeadingJumpGlide.approachOffset(from: 0, to: 500, viewportHeight: 800))
        XCTAssertEqual(HeadingJumpGlide.approachOffset(from: 0, to: 5000, viewportHeight: 800), 4200)
        XCTAssertEqual(HeadingJumpGlide.approachOffset(from: 5000, to: 0, viewportHeight: 800), 800)
    }

    // MARK: A dragged table row or column

    private let lines = [TableLineArrangement.Line(start: 0, length: 40), TableLineArrangement.Line(start: 40, length: 60),
                         TableLineArrangement.Line(start: 100, length: 30)]

    func testTheLinesPassedMakeRoomForTheDraggedOne() {
        let down = TableLineArrangement(lines: lines, dragged: 0, target: 2)
        XCTAssertEqual(down.offsets, [0, -40, -40])
        XCTAssertEqual(down.landing, 90, "It ends where the line it passed ended.")
        let up = TableLineArrangement(lines: lines, dragged: 2, target: 0)
        XCTAssertEqual(up.offsets, [30, 30, 0])
        XCTAssertEqual(up.landing, 0)
    }

    func testColumnsFromRightToLeftMakeRoomTheOtherWay() {
        let fromTheRight = [TableLineArrangement.Line(start: 200, length: 100), TableLineArrangement.Line(start: 100, length: 100),
                            TableLineArrangement.Line(start: 0, length: 100)]
        let arrangement = TableLineArrangement(lines: fromTheRight, dragged: 0, target: 1)
        XCTAssertEqual(arrangement.offsets, [0, 100, 0])
        XCTAssertEqual(arrangement.landing, 100)
    }

    func testADragBackToItsPlaceMovesNothing() {
        let arrangement = TableLineArrangement(lines: lines, dragged: 1, target: 1)
        XCTAssertEqual(arrangement.offsets, [0, 0, 0])
        XCTAssertEqual(arrangement.landing, 40)
    }

    // MARK: A code block's box

    func testALinesSliceHasCornersOnlyWhereTheBoxEnds() {
        let slice = CGRect(x: 0, y: 100, width: 300, height: 20)
        let middle = CodeBlockBoxOutline(slice: slice, cornerRadius: 8, isFirstLine: false, isLastLine: false)
        XCTAssertLessThan(middle.fillRect.minY, slice.minY - 2 * 8, "Its corners are far outside the slice.")
        XCTAssertGreaterThan(middle.fillRect.maxY, slice.maxY + 2 * 8)
        let first = CodeBlockBoxOutline(slice: slice, cornerRadius: 8, isFirstLine: true, isLastLine: false)
        XCTAssertEqual(first.fillRect.minY, slice.minY)
        XCTAssertGreaterThan(first.fillRect.maxY, slice.maxY + 2 * 8)
        let alone = CodeBlockBoxOutline(slice: slice, cornerRadius: 40, isFirstLine: true, isLastLine: true)
        XCTAssertEqual(alone.fillRect, slice)
        XCTAssertEqual(alone.radius, 10, "No rounder than the slice is high.")
    }
}
