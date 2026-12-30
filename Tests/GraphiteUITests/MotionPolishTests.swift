/**
 * File: MotionPolishTests.swift
 * -----------------------------
 * Layer: Tests (GraphiteUI)
 * Description: The camera preview's resize, the suggestion list's side, the drawing editor's place after a window
 *              changed, the bar's title after a rename, and a scan that was not saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MotionPolishTests: XCTestCase {
    func testAResizeFromTheLeadingSideGrowsTowardsTheLeft() {
        XCTAssertEqual(RecordingPreviewLayout.width(startingAt: 240, draggedBy: -60, fromLeadingEdge: true), 300)
        XCTAssertEqual(RecordingPreviewLayout.width(startingAt: 240, draggedBy: 60, fromLeadingEdge: false), 300)
    }

    func testTheSuggestionListLeavesASideWithOneRowForOneWithMore() {
        XCTAssertFalse(CompletionPopupPlacement.keepsSide(room: 50, otherRoom: 400, rowHeight: 48, wholeHeight: 300))
        XCTAssertTrue(CompletionPopupPlacement.keepsSide(room: 120, otherRoom: 400, rowHeight: 48, wholeHeight: 300))
        XCTAssertTrue(CompletionPopupPlacement.keepsSide(room: 50, otherRoom: 20, rowHeight: 48, wholeHeight: 300))
        XCTAssertTrue(CompletionPopupPlacement.keepsSide(room: 56, otherRoom: 400, rowHeight: 48, wholeHeight: 56), "a list of one row is whole")
    }

    func testAPlaceMeasuredInAWindowOfAnotherSizeGivesWayToTheMiddle() {
        let edited = DrawingBeingEdited()
        let frame = CGRect(x: 20, y: 30, width: 100, height: 80)
        edited.takeSource((frame: frame, windowSize: CGSize(width: 800, height: 600)))
        XCTAssertEqual(edited.sourcePlace(inWindowOfSize: CGSize(width: 800, height: 600)), frame)
        XCTAssertEqual(edited.sourcePlace(inWindowOfSize: CGSize(width: 600, height: 800)), CGRect(x: 250, y: 360, width: 100, height: 80))
        edited.sourceFrame = nil
        XCTAssertEqual(edited.sourcePlace(inWindowOfSize: CGSize(width: 600, height: 800)), .zero)
    }

    func testARenamedNoteStaysNamedInTheBar() throws {
        let titleInBar = NoteTitleInBar()
        let earlierNote = try VaultPath("Earlier.md"), note = try VaultPath("Later.md")
        titleInBar.recordReadingTitle(bottom: 80, of: earlierNote)
        titleInBar.followReading(note: earlierNote, visibleTop: 90)
        titleInBar.renameReading(from: earlierNote, to: note)
        XCTAssertEqual(titleInBar.scrolledAwayNote, note)
        titleInBar.followReading(note: note, visibleTop: 0)
        XCTAssertNil(titleInBar.scrolledAwayNote)
    }
}
