/**
 * File: NoteViewArrivalTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: How long the view a note leaves stays on screen: until the other has its text in place and its pictures
 *              drawn, never longer than its limits.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class NoteViewArrivalTests: XCTestCase {
    private let clock = ManualClock()
    private let undrawnContent = UndrawnNoteContent()
    private lazy var arrival = NoteViewArrival(undrawnContent: undrawnContent, clock: clock)

    /// Lets the arrival look `count` times, a check interval apart.
    private func look(_ count: Int) async throws {
        for _ in 0..<count where arrival.viewStillShown != nil {
            try await clock.awaitPendingSleepers()
            clock.advance(by: NoteViewArrival.checkInterval)
            await ManualClock.letResumedTasksRun()
        }
    }

    private func looks(in duration: Duration) -> Int { Int((duration / NoteViewArrival.checkInterval).rounded(.up)) }

    func testTheViewLeftStaysUntilTheOtherHasItsText() async throws {
        arrival.keep(.reading)
        XCTAssertTrue(arrival.showsReadingView(in: .livePreview))
        XCTAssertEqual(arrival.editorMode(in: .livePreview), .livePreview, "The editor arrives behind it")
        arrival.textIsPlaced(inReadingView: true)
        try await look(10)
        XCTAssertEqual(arrival.viewStillShown, .reading, "The view left says nothing about the one arriving")
        arrival.textIsPlaced(inReadingView: false)
        try await look(NoteViewArrival.drawnChecksNeeded)
        XCTAssertNil(arrival.viewStillShown)
        XCTAssertFalse(arrival.showsReadingView(in: .livePreview))
    }

    func testAnEditorLeftKeepsItsModeWhileItIsShown() {
        arrival.keep(.source)
        XCTAssertFalse(arrival.showsReadingView(in: .reading))
        XCTAssertEqual(arrival.editorMode(in: .reading), .source)
        XCTAssertTrue(arrival.isReturn(to: .livePreview))
        XCTAssertFalse(arrival.isReturn(to: .reading))
        arrival.end()
        XCTAssertNil(arrival.editorMode(in: .reading))
        XCTAssertFalse(arrival.isReturn(to: .livePreview))
    }

    func testItWaitsForAPictureAndNoLongerThanItsLimit() async throws {
        let picture = UUID()
        undrawnContent.follow(picture) { true }
        arrival.keep(.livePreview)
        arrival.textIsPlaced(inReadingView: true)
        try await look(5)
        XCTAssertEqual(arrival.viewStillShown, .livePreview)
        undrawnContent.follow(picture) { false }
        try await look(NoteViewArrival.drawnChecksNeeded)
        XCTAssertNil(arrival.viewStillShown, "Shown once the picture is drawn")

        undrawnContent.follow(picture) { true }
        arrival.keep(.livePreview)
        arrival.textIsPlaced(inReadingView: true)
        try await look(looks(in: NoteViewArrival.longestWaitForPictures))
        XCTAssertEqual(arrival.viewStillShown, .livePreview, "Counted from the look that found the text in place")
        try await look(1)
        XCTAssertNil(arrival.viewStillShown, "A slow PDF does not hold up the switch")
        undrawnContent.forget(picture)
        XCTAssertTrue(undrawnContent.isEmpty)
    }

    func testAViewThatNeverSaysItsTextIsPlacedShowsInTheEnd() async throws {
        arrival.keep(.livePreview)
        let lookCount = looks(in: NoteViewArrival.longestWaitForText)
        try await look(lookCount - 1)
        XCTAssertEqual(arrival.viewStillShown, .livePreview)
        try await look(1)
        XCTAssertNil(arrival.viewStillShown)
    }

    func testAnotherSwitchStartsTheWaitAgain() async throws {
        arrival.keep(.reading)
        arrival.textIsPlaced(inReadingView: false)
        try await look(1)
        arrival.keep(.livePreview)
        await ManualClock.letResumedTasksRun()
        try await look(5)
        XCTAssertEqual(arrival.viewStillShown, .livePreview, "The text placed was the former switch's")
        arrival.end()
        XCTAssertNil(arrival.viewStillShown)
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(clock.pendingSleepCount, 0, "Nothing goes on looking")
    }
}
