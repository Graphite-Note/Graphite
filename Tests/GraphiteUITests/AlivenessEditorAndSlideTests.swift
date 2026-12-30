/**
 * File: AlivenessEditorAndSlideTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What holds still and what moves (Docs/UX-aliveness-todo.md): the suggestions list keeps its side and its
 *              left edge while open, a slide's drag turns or springs back, and a PDF's page rows keep their identity
 *              through page changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class AlivenessEditorAndSlideTests: XCTestCase {
    private let pane = CGSize(width: 834, height: 700)

    private func caret(x: CGFloat, y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 2, height: 22) }

    func testAListKeepsItsSideAndLeftEdgeWhileTheQueryIsTyped() {
        let line = caret(x: 100, y: 500)
        let opened = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 20)
        XCTAssertTrue(opened.opensAbove)
        let anchor = CompletionListAnchor(opensAbove: opened.opensAbove, caretX: line.minX)
        let typedLine = caret(x: 160, y: 500)
        let narrowed = CompletionPopupPlacement(caret: typedLine, paneSize: pane, itemCount: 1, anchor: anchor)
        XCTAssertTrue(narrowed.opensAbove, "One row would fit below, and the list stays above.")
        XCTAssertEqual(narrowed.frame.maxY, typedLine.minY - 6)
        XCTAssertEqual(narrowed.frame.minX, opened.frame.minX)
    }

    func testAListChangesSideOnlyWhenTheHeldOneHasNoRoomForARow() {
        let anchor = CompletionListAnchor(opensAbove: true, caretX: 100)
        let placement = CompletionPopupPlacement(caret: caret(x: 100, y: 30), paneSize: pane, itemCount: 4, anchor: anchor)
        XCTAssertFalse(placement.opensAbove)
    }

    @MainActor func testAListOfAnotherQueryIsPlacedAfresh() {
        let hold = CompletionListHold()
        func place(start: Int, caretX: CGFloat) -> CompletionPopupPlacement {
            hold.placement(listStart: start, caret: caret(x: caretX, y: 100)) { anchor in
                CompletionPopupPlacement(caret: caret(x: caretX, y: 100), paneSize: pane, itemCount: 3, anchor: anchor)
            }
        }
        XCTAssertEqual(place(start: 4, caretX: 200).frame.minX, 188)
        XCTAssertEqual(place(start: 4, caretX: 260).frame.minX, 188, "Typing on does not slide it.")
        XCTAssertEqual(place(start: 40, caretX: 300).frame.minX, 288)
        hold.release()
        XCTAssertEqual(place(start: 40, caretX: 320).frame.minX, 308)
    }

    func testADragTurnsFarEnoughOrFlickedAndElseSpringsBack() {
        XCTAssertEqual(SlideDragMotion.move(translation: -300, velocity: 0, width: 1_000), .next)
        XCTAssertEqual(SlideDragMotion.move(translation: 300, velocity: 0, width: 1_000), .previous)
        XCTAssertEqual(SlideDragMotion.move(translation: -60, velocity: -2_500, width: 1_000), .next, "A flick turns.")
        XCTAssertNil(SlideDragMotion.move(translation: -100, velocity: 0, width: 1_000), "A short slow drag stays.")
        XCTAssertNil(SlideDragMotion.move(translation: -400, velocity: 6_000, width: 1_000), "Flicked back.")
        XCTAssertNil(SlideDragMotion.move(translation: -5, velocity: -4_000, width: 1_000), "Hardly moved.")
    }

    func testASlideThatCannotTurnGivesOnlyALittle() {
        XCTAssertEqual(SlideDragMotion.followedShare(translation: -250, width: 1_000, turnsSlide: true), -0.25)
        let held = SlideDragMotion.followedShare(translation: -800, width: 1_000, turnsSlide: false)
        XCTAssertLessThan(held, 0)
        XCTAssertGreaterThan(held, -SlideDragMotion.resistanceShare)
    }

    @MainActor func testAMovedPagesRowGoesWithItAndOthersStay() {
        var nextIdentifier = 5
        // Page 0 moved after page 2, with all five rows known.
        let moved = PDFPageRowIdentity.reconciled(previous: [0, 1, 2, 3, 4], pageCount: 5, window: 0..<5, known: [0: 1, 1: 2, 2: 0, 3: 3, 4: 4],
                                                  nextIdentifier: &nextIdentifier)
        XCTAssertEqual(moved, [1, 2, 0, 3, 4])
        XCTAssertEqual(nextIdentifier, 5)
    }

    @MainActor func testADeletedRowGoesAndAnInsertedOneIsNew() {
        var nextIdentifier = 5
        let deleted = PDFPageRowIdentity.reconciled(previous: [0, 1, 2, 3, 4], pageCount: 4, window: 0..<4, known: [0: 0, 1: 2, 2: 3, 3: 4],
                                                    nextIdentifier: &nextIdentifier)
        XCTAssertEqual(deleted, [0, 2, 3, 4])
        let inserted = PDFPageRowIdentity.reconciled(previous: deleted, pageCount: 5, window: 0..<5, known: [0: 0, 2: 2, 3: 3, 4: 4],
                                                     nextIdentifier: &nextIdentifier)
        XCTAssertEqual(inserted, [0, 5, 2, 3, 4])
    }

    @MainActor func testADocumentReadAgainKeepsEveryRowsPlace() {
        var nextIdentifier = 3
        let identifiers = PDFPageRowIdentity.reconciled(previous: [0, 1, 2], pageCount: 4, window: 0..<4, known: [:], nextIdentifier: &nextIdentifier)
        XCTAssertEqual(identifiers, [0, 1, 2, 3])
    }
}
