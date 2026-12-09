/**
 * File: ListeningMenuStateTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What Read Aloud's menu in the Mac's menu bar offers from where reading is: Play or Pause, a section or a
 *              page, and what is dimmed. Pure values, so nothing is spoken.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import XCTest
@testable import GraphiteUI

final class ListeningMenuStateTests: XCTestCase {
    func testNothingReadDimsEveryItem() {
        let state = ReadAloudMenuState()
        XCTAssertFalse(state.canPlayOrPause)
        XCTAssertFalse(state.canGoToPreviousSentence)
        XCTAssertFalse(state.canGoToNextSentence)
        XCTAssertEqual(state.playPauseTitle, "Play")
    }

    func testPlayBecomesPauseWhileSpeakingAndWaitsWhilePreparing() {
        var state = ReadAloudMenuState(hasDocument: true, isSpeaking: true)
        XCTAssertEqual(state.playPauseTitle, "Pause")
        XCTAssertTrue(state.canPlayOrPause)
        state.isPreparing = true
        XCTAssertFalse(state.canPlayOrPause, "A voice still preparing the passage has nothing to play yet.")
    }

    func testASentenceBackReachesThePreviousSectionAtASectionsStart() {
        let state = ReadAloudMenuState(hasDocument: true, canMoveToPreviousSentence: false, canMoveToNextSentence: true, canSkipBackward: true)
        XCTAssertTrue(state.canGoToPreviousSentence, "As the player's button does.")
        XCTAssertTrue(state.canGoToNextSentence)
    }

    func testAPDFSkipsByPage() {
        XCTAssertEqual(ReadAloudMenuState(isReadingPDF: true).previousSectionTitle, "Previous Page")
        XCTAssertEqual(ReadAloudMenuState(isReadingPDF: true).nextSectionTitle, "Next Page")
        XCTAssertEqual(ReadAloudMenuState().nextSectionTitle, "Next Section")
    }
}
