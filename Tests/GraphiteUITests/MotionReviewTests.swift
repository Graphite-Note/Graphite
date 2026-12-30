/**
 * File: MotionReviewTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: What the reading of the motion work before version 66 found: a slow search's rows that swapped back and
 *              forth, a tab switch animated as a warning strip, a second quick swipe on a calendar, the picture of a very long
 *              table, two page rows with one identifier, and a drawing editor made again while open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MotionReviewTests: XCTestCase {
    func testAWaitStartedAgainForTheSameQueryKeepsSayingThatItIsSearching() {
        var answers = SidebarSearchAnswerHold()
        answers.settle(SidebarSearchAnswerHold.Answer(state: .noMatches, query: "a"))
        let running = SidebarSearchAnswerHold.Answer(state: .searching, query: "ab")
        answers.startTiming("ab")
        XCTAssertEqual(answers.shown(running).state, .noMatches)
        answers.becomeSlow("ab")
        XCTAssertEqual(answers.shown(running), running)
        // The row that replaced the old one starts the wait again.
        answers.startTiming("ab")
        XCTAssertEqual(answers.shown(running), running)
        XCTAssertTrue(answers.hasAnswer)
        // Another letter is another wait.
        answers.startTiming("abc")
        XCTAssertEqual(answers.shown(SidebarSearchAnswerHold.Answer(state: .searching, query: "abc")).state, .noMatches)
    }

    func testAnotherDocumentInThePaneIsNotAStripArriving() {
        let shown = WarningStripsShown(document: 2, strips: true)
        XCTAssertFalse(shown.isAChangeOfStrips(from: 1))
        XCTAssertTrue(shown.isAChangeOfStrips(from: 2))
    }

    func testASwipeDuringASlideStartsFromThePeriodBeingSlidTo() {
        XCTAssertEqual(PeriodSwipe.shownPosition(10, finishingSlideTo: 11), 11)
        XCTAssertEqual(PeriodSwipe.shownPosition(10, finishingSlideTo: nil), 10)
    }

    func testTwoRowsOfThePageListNeverShareAnIdentifier() {
        var next = 10
        let identifiers = PDFPageRowIdentity.reconciled(previous: [0, 1, 2], pageCount: 3, window: 0..<3, known: [0: 1, 1: 1],
                                                        nextIdentifier: &next)
        XCTAssertEqual(Set(identifiers).count, 3)
        XCTAssertEqual(identifiers.first, 1)
    }

    func testTheEditorKeepsTheWayItOpenedWhileItIsOpen() throws {
        let edited = DrawingBeingEdited()
        edited.sourceFrame = CGRect(x: 10, y: 10, width: 100, height: 80)
        edited.request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                              title: "Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .svg)
        let opened = edited.zoomsFromSource
        XCTAssertEqual(opened, !GraphiteMotion.isReduced)
        edited.sourceFrame = nil
        XCTAssertEqual(edited.zoomsFromSource, opened)
    }

    func testAVeryLongTableIsDraggedWithoutAPicture() {
        XCTAssertTrue(TableLineDragPicture.isSmallEnoughToPicture(CGSize(width: 800, height: 40 * 38)))
        XCTAssertFalse(TableLineDragPicture.isSmallEnoughToPicture(CGSize(width: 800, height: 300 * 38)))
        XCTAssertFalse(TableLineDragPicture.isSmallEnoughToPicture(CGSize(width: 300, height: 4_100)))
    }
}
