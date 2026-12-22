/**
 * File: StandInsBeforeResultsTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What lists say before their first results: nothing is said to be missing until it was looked for, in the Link
 *              to Note sheet and in the Links panel; and the words under the calendar's capture field, which count its lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class StandInsBeforeResultsTests: XCTestCase {
    // MARK: Link to Note

    func testTheLinkSheetSaysNothingIsMissingBeforeItHasSearched() throws {
        var results = NoteLinkPickerResults()
        XCTAssertEqual(results.emptyState, .searching)
        XCTAssertFalse(results.nextSearchWaitsForTyping, "The first list is not held back for typing.")

        results.show([], for: "")
        XCTAssertEqual(results.emptyState, .noNotes)
        XCTAssertTrue(results.nextSearchWaitsForTyping)

        results.show([try VaultPath("Biology.md")], for: "bio")
        XCTAssertNil(results.emptyState)
    }

    /// The words named are those that were searched for, not the ones being typed.
    func testNoMatchesNamesTheWordsThatWereSearchedFor() {
        var results = NoteLinkPickerResults()
        results.show([], for: "zeb")
        XCTAssertEqual(results.emptyState, .noMatches(query: "zeb"))
    }

    // MARK: Linked mentions

    func testAPanelSaysThereAreNoMentionsOnlyOfTheNoteItLookedFor() throws {
        let shown = try VaultPath("Shown.md"), previous = try VaultPath("Previous.md")
        typealias StandIn = NoteLinksInspector.MentionsStandIn
        XCTAssertEqual(StandIn(isEmpty: true, readPath: nil, shownPath: shown), .searching)
        XCTAssertEqual(StandIn(isEmpty: true, readPath: previous, shownPath: shown), .searching)
        XCTAssertEqual(StandIn(isEmpty: true, readPath: shown, shownPath: shown), .noMentions)
        XCTAssertNil(StandIn(isEmpty: false, readPath: shown, shownPath: shown))
    }

    // MARK: Capture

    func testTheCaptureFieldCountsTheLinesItAdded() async throws {
        let model = CalendarPanelModel(today: CalendarDay(year: 2026, month: 12, day: 21))
        func actions(writing: Bool) -> CalendarPanelActions {
            CalendarPanelActions(dailyNoteDays: { [] }, eventAccess: { _ in .refused }, events: { _ in [] }, openDailyNote: { _ in },
                                 openEventNote: { _ in }, opensDailyNotes: true, captureIntoTodaysNote: { _ in writing })
        }
        model.toggleCapture()
        XCTAssertNil(model.captureConfirmation)
        model.captureText = "Milk"
        _ = await model.addCapture(actions: actions(writing: true))
        XCTAssertEqual(model.captureConfirmation, "Added to today's note.")
        model.captureText = "Eggs"
        _ = await model.addCapture(actions: actions(writing: true))
        XCTAssertEqual(model.captureConfirmation, "Added 2 lines to today's note.")

        model.captureText = "Bread"
        _ = await model.addCapture(actions: actions(writing: false))
        XCTAssertEqual(model.capturedLineCount, 2, "A line that was not written is not counted, nor felt.")
        XCTAssertEqual(model.captureText, "Bread")
        model.toggleCapture()
        XCTAssertNil(model.captureConfirmation)
    }
}
