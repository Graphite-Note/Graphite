/**
 * File: CompletionPopupPlacementTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Where the suggestions list goes beside the cursor's line, and how tall it is, so it never covers the
 *              line being typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteUI

final class CompletionPopupPlacementTests: XCTestCase {
    private let caretHeight: CGFloat = 22

    private func caret(atHeight y: CGFloat) -> CGRect { CGRect(x: 40, y: y, width: 2, height: caretHeight) }

    func testTheListGoesBelowTheLineWhenItFits() {
        let placement = CompletionPopupPlacement(caret: caret(atHeight: 100), paneSize: CGSize(width: 834, height: 1_000), itemCount: 20)
        XCTAssertEqual(placement.frame.minY, 128)
        XCTAssertEqual(placement.frame.height, CompletionPopup.maximumHeight)
    }

    func testAShortListIsAsTallAsItsRows() {
        let placement = CompletionPopupPlacement(caret: caret(atHeight: 100), paneSize: CGSize(width: 834, height: 1_000), itemCount: 2)
        XCTAssertEqual(placement.frame.height, 2 * 48 + 8)
    }

    func testTheListGoesAboveTheLineWhenOnlyThatFits() {
        let line = caret(atHeight: 600)
        let placement = CompletionPopupPlacement(caret: line, paneSize: CGSize(width: 834, height: 700), itemCount: 20)
        XCTAssertEqual(placement.frame.maxY, line.minY - 6)
        XCTAssertEqual(placement.frame.height, CompletionPopup.maximumHeight)
    }

    /// Found by real typing on an iPhone simulator: with the keyboard up, the list fitted on neither side and was pinned
    /// to the top of the pane, over the line being typed.
    func testWhenItFitsNeitherSideItTakesTheRoomierOneShorterAndLeavesTheLineVisible() {
        let line = caret(atHeight: 180)
        let pane = CGSize(width: 402, height: 330)
        let placement = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 20)
        XCTAssertFalse(placement.frame.intersects(line), "The line being typed shows: \(placement.frame) against \(line)")
        XCTAssertLessThan(placement.frame.height, CompletionPopup.maximumHeight)
        XCTAssertGreaterThanOrEqual(placement.frame.minY, 8)
        XCTAssertEqual(placement.frame.maxY, line.minY - 6, "Above, where there is more room.")
        let lowLine = caret(atHeight: 60)
        let below = CompletionPopupPlacement(caret: lowLine, paneSize: pane, itemCount: 20)
        XCTAssertEqual(below.frame.minY, lowLine.maxY + 6, "Below, where there is more room.")
        XCTAssertLessThanOrEqual(below.frame.maxY, pane.height - 8)
    }

    func testTheListStaysInsideThePanesWidth() {
        let placement = CompletionPopupPlacement(caret: CGRect(x: 380, y: 50, width: 2, height: 22), paneSize: CGSize(width: 402, height: 800), itemCount: 5)
        XCTAssertLessThanOrEqual(placement.frame.maxX, 402)
        XCTAssertGreaterThanOrEqual(placement.frame.minX, 8)
    }

    /// The phone's list is as wide as the note less a margin on each side, wherever the cursor is, and says which way it
    /// opens, so it grows from the cursor's line.
    func testOnAPhoneTheListFillsTheWidthAndSaysWhichWayItOpens() {
        let pane = CGSize(width: 390, height: 330)
        let below = CompletionPopupPlacement(caret: CGRect(x: 300, y: 40, width: 2, height: 22), paneSize: pane, itemCount: 3, fillsWidth: true)
        XCTAssertEqual(below.frame.minX, 8)
        XCTAssertEqual(below.frame.width, 390 - 16)
        XCTAssertFalse(below.opensAbove)
        let above = CompletionPopupPlacement(caret: CGRect(x: 20, y: 280, width: 2, height: 22), paneSize: pane, itemCount: 3, fillsWidth: true)
        XCTAssertTrue(above.opensAbove)
        XCTAssertEqual(above.frame.width, 390 - 16)
        let elsewhere = CompletionPopupPlacement(caret: CGRect(x: 20, y: 40, width: 2, height: 22), paneSize: CGSize(width: 834, height: 900), itemCount: 3)
        XCTAssertEqual(elsewhere.frame.width, CompletionPopup.width, "The iPad and the Mac keep the list beside the cursor.")
    }

    /// On a phone the note runs under the navigation bar: a list opening above a line near the top never goes under the
    /// bar, it opens below the line instead.
    func testTheListNeverOpensUnderThePhonesNavigationBar() {
        let pane = CGSize(width: 390, height: 460)
        let line = CGRect(x: 20, y: 300, width: 2, height: 22)
        let withoutBar = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 4, fillsWidth: true)
        XCTAssertTrue(withoutBar.opensAbove)
        let underBar = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 4, fillsWidth: true, topInset: 101)
        XCTAssertGreaterThanOrEqual(underBar.frame.minY, 101)
        let nearTopLine = CGRect(x: 20, y: 150, width: 2, height: 22)
        let nearTop = CompletionPopupPlacement(caret: nearTopLine, paneSize: pane, itemCount: 4, fillsWidth: true, topInset: 101)
        XCTAssertFalse(nearTop.opensAbove)
    }

    /// The phone's note runs under the keyboard too: a list that would open down behind it opens above the line.
    func testTheListNeverOpensBehindTheKeyboard() {
        let pane = CGSize(width: 390, height: 800)
        let line = CGRect(x: 20, y: 400, width: 2, height: 22)
        XCTAssertFalse(CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 4, fillsWidth: true, topInset: 101).opensAbove)
        let aboveKeyboard = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 4, fillsWidth: true, topInset: 101, bottomInset: 336)
        XCTAssertTrue(aboveKeyboard.opensAbove)
        XCTAssertLessThan(aboveKeyboard.frame.maxY, line.minY)
    }

    /// At the largest text sizes a phone's rows are taller: one suggestion gets a whole row, and two rows still fit where
    /// the usual largest height holds fewer (a fixed 48-point row cut the name off, 2026-12-02).
    func testRowsGrowWithTheTextSize() {
        XCTAssertEqual(CompletionPopupPlacement.rowHeight(lineHeight: CompletionPopupPlacement.lineHeight), 48, "The standard row is unchanged.")
        XCTAssertEqual(CompletionPopupPlacement.rowHeight(lineHeight: 68), 94, "The padding stays; the line grows.")
        let pane = CGSize(width: 402, height: 900)
        let line = CGRect(x: 20, y: 100, width: 2, height: 60)
        let one = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 1, fillsWidth: true, rowHeight: 94)
        XCTAssertEqual(one.frame.height, 94 + 8)
        let many = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 9, fillsWidth: true, rowHeight: 150)
        XCTAssertEqual(many.frame.height, 2 * 150 + 8, "Two rows, past the usual \(CompletionPopup.maximumHeight) points.")
        let standard = CompletionPopupPlacement(caret: line, paneSize: pane, itemCount: 9, fillsWidth: true)
        XCTAssertEqual(standard.frame.height, CompletionPopup.maximumHeight, "The standard size keeps its largest height.")
    }
}
