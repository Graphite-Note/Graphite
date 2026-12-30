/**
 * File: SheetAndListFeedbackTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What lists, sheets and drops show while their contents change.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class SheetAndListFeedbackTests: XCTestCase {
    private typealias Answer = SidebarSearchAnswerHold.Answer

    func testSearchKeepsItsLastAnswerUntilTheNextSearchIsSlow() {
        var answers = SidebarSearchAnswerHold()
        let noMatches = Answer(state: .noMatches, query: "a")
        answers.settle(noMatches)

        let searching = Answer(state: .searching, query: "ab")
        answers.settle(searching)
        XCTAssertEqual(answers.shown(searching), noMatches)

        answers.becomeSlow("ab")
        XCTAssertEqual(answers.shown(searching), searching)
        let answered = Answer(state: .noMatches, query: "ab")
        XCTAssertEqual(answers.shown(answered), answered)
    }

    func testTheFirstSearchHasNoEarlierAnswerToKeep() {
        let searching = Answer(state: .searching, query: "a")
        XCTAssertEqual(SidebarSearchAnswerHold().shown(searching), searching)
    }

    func testDropConfirmationNamesOneItemAndCountsSeveral() {
        XCTAssertNil(NoteEndDrop.confirmation(forAdded: []))
        XCTAssertEqual(NoteEndDrop.confirmation(forAdded: ["Plan.png"]), "“Plan.png” was added to the end of the note.")
        XCTAssertEqual(NoteEndDrop.confirmation(forAdded: ["a", "b"]), "2 items were added to the end of the note.")
    }

    func testAPluginJustInstalledDoesNotOfferAnUpdate() {
        XCTAssertEqual(CommunityPluginInstallPhase(isInstalled: false, isInstalling: false, wasJustInstalled: false), .install)
        XCTAssertEqual(CommunityPluginInstallPhase(isInstalled: true, isInstalling: false, wasJustInstalled: false), .update)
        XCTAssertEqual(CommunityPluginInstallPhase(isInstalled: true, isInstalling: true, wasJustInstalled: true), .installing)
        XCTAssertEqual(CommunityPluginInstallPhase(isInstalled: true, isInstalling: false, wasJustInstalled: true), .installed)
    }

    func testADraggedFolderDoesNotOpenUnderItself() throws {
        let folder = try VaultPath("Projects")
        XCTAssertTrue(LibraryFolderSpringLoading.opens(folder, draggedRawPaths: ["Note.md"]))
        XCTAssertFalse(LibraryFolderSpringLoading.opens(folder, draggedRawPaths: ["Projects"]))
    }

    func testATranscriptKeepsItsShapeWhileItsProgressMoves() {
        XCTAssertEqual(RecordingTranscripts.Stage.transcribing(part: 0.1).kind, RecordingTranscripts.Stage.transcribing(part: 0.9).kind)
        XCTAssertNotEqual(RecordingTranscripts.Stage.preparing.kind, RecordingTranscripts.Stage.transcribing(part: 0).kind)
    }

    func testHeadingsOfAnEarlierQueryStayOnlyWhileTheyStillMatch() throws {
        let path = try VaultPath("Note.md")
        let headings = ["Weekly plan", "Weather"].map { heading in
            QuickSwitcherHeadingMatch(path: path, heading: heading, score: 1, matchedRanges: [])
        }
        XCTAssertEqual(QuickSwitcherHeadingRows.stillMatching(headings, query: "week").map(\.heading), ["Weekly plan"])
        XCTAssertTrue(QuickSwitcherHeadingRows.stillMatching(headings, query: "w").isEmpty)
    }
}
