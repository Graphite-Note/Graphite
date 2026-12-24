/**
 * File: InkReplayModelTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A replay's opening, playing, moving in time, following the writing and closing, with a recording without sound and a clock moved by hand.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import PDFKit
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class InkReplayModelTests: XCTestCase {
    private struct OpenedReplay {
        let model: InkReplayModel
        let session: PDFSession
        let audio: SilentReplayAudio
        let display: NotedReplayDisplay
        let clock: ManualClock
        let vault: TemporaryVault
    }

    /// What the model made, which it alone holds.
    private final class Made {
        var audio: SilentReplayAudio?
        var audioLocation: URL?
        var display: NotedReplayDisplay?
    }

    private func model(clock: ManualClock, made: Made, length: Double? = InkReplayTestNotebook.recordingSeconds) -> InkReplayModel {
        InkReplayModel(clock: clock, makeAudio: { location in
            let audio = SilentReplayAudio(length: length)
            made.audio = audio
            made.audioLocation = location
            return audio
        }, makeDisplay: { _, _, _, actions in
            let display = NotedReplayDisplay(actions: actions)
            made.display = display
            return display
        })
    }

    private func openedReplay() async throws -> OpenedReplay {
        let vault = try TemporaryVault.make(prefix: "InkReplayModel", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        let clock = ManualClock(), made = Made()
        let model = model(clock: clock, made: made)
        await model.findRecordings(in: session)
        let recording = try XCTUnwrap(model.recordings.first)
        XCTAssertEqual(model.recordings.count, 1)
        XCTAssertEqual(recording.name, "Optics - Lecture")
        model.open(recording, in: session, view: PDFView(), vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { model.phase == .ready }
        XCTAssertEqual(made.audioLocation?.lastPathComponent, "Optics - Lecture.m4a")
        return OpenedReplay(model: model, session: session, audio: try XCTUnwrap(made.audio), display: try XCTUnwrap(made.display), clock: clock, vault: vault)
    }

    /// The recording is at `seconds` as the model next looks.
    private func advance(_ replay: OpenedReplay, to seconds: Double) async throws {
        replay.audio.currentSeconds = seconds
        try await lookAtTheRecording(replay)
        try await waitUntil("the replay is at \(seconds)") { replay.model.elapsedSeconds == seconds }
    }

    private func lookAtTheRecording(_ replay: OpenedReplay) async throws {
        try await waitUntil("the replay waits for its next look") { replay.clock.pendingSleepCount == 1 }
        replay.clock.advance(by: InkReplayModel.updateInterval)
    }

    // MARK: Playing

    func testItOpensPausedAtTheStartAndShowsTheWritingAsTheRecordingPlays() async throws {
        let replay = try await openedReplay()
        XCTAssertFalse(replay.model.isPlaying)
        XCTAssertEqual(replay.model.lengthSeconds, 60)
        XCTAssertEqual(replay.display.shownSeconds, [0])

        replay.model.play()
        XCTAssertTrue(replay.audio.isPlaying)
        XCTAssertEqual(replay.display.followedPages, [0], "The page the first writing goes on.")
        try await advance(replay, to: 6)
        XCTAssertEqual(replay.display.shownSeconds.last, 6)
        try await advance(replay, to: 13)
        XCTAssertEqual(replay.display.followedPages, [0, 2], "The writing went on on the third page.")
        try await advance(replay, to: 21)
        XCTAssertEqual(replay.display.followedPages, [0, 2, 0])
        try await advance(replay, to: 22)
        XCTAssertEqual(replay.display.followedPages, [0, 2, 0], "A page is asked for once.")

        replay.model.pause()
        XCTAssertFalse(replay.audio.isPlaying)
        try await waitUntil("nothing runs while it is paused") { replay.clock.pendingSleepCount == 0 }
    }

    func testAtItsEndItStopsAndPlaysAgainFromTheStart() async throws {
        let replay = try await openedReplay()
        replay.model.play()
        try await waitUntil("the replay waits for its next look") { replay.clock.pendingSleepCount == 1 }
        replay.audio.end()
        try await lookAtTheRecording(replay)
        try await waitUntil("the replay has stopped") { !replay.model.isPlaying }
        XCTAssertEqual(replay.model.elapsedSeconds, 60)
        XCTAssertEqual(replay.display.shownSeconds.last, 60, "All the writing is there.")
        replay.model.play()
        XCTAssertEqual(replay.audio.currentSeconds, 0)
        XCTAssertTrue(replay.model.isPlaying)
        replay.model.close()
    }

    func testTheSpeedChangesWhileItPlaysAndIsKeptForTheNextPlay() async throws {
        let replay = try await openedReplay()
        replay.model.choose(speed: 1.5)
        XCTAssertFalse(replay.audio.isPlaying, "Choosing a speed does not start it.")
        replay.model.play()
        replay.model.choose(speed: 2)
        XCTAssertEqual(replay.audio.speeds, [1.5, 2])
        replay.model.close()
    }

    // MARK: Moving in time

    func testATappedStrokeGoesToWhenItWasWritten() async throws {
        let replay = try await openedReplay()
        replay.display.actions.personScrolled()
        replay.display.actions.strokeWasChosen(12)
        XCTAssertEqual(replay.audio.currentSeconds, 12)
        XCTAssertEqual(replay.model.elapsedSeconds, 12)
        XCTAssertEqual(replay.display.shownSeconds.last, 12)
        XCTAssertTrue(replay.model.followsWriting, "Choosing a moment follows it again.")
        XCTAssertEqual(replay.display.followedPages.last, 2)
        replay.model.seek(to: 1_000)
        XCTAssertEqual(replay.model.elapsedSeconds, 60)
        replay.model.seek(to: -5)
        XCTAssertEqual(replay.model.elapsedSeconds, 0)
    }

    func testDraggingTheSliderShowsEachTimeAndMovesTheRecordingOnceLetGo() async throws {
        let replay = try await openedReplay()
        replay.model.play()
        replay.model.scrubbingDidChange(isScrubbing: true)
        replay.model.scrub(to: 10)
        replay.model.scrub(to: 25)
        XCTAssertEqual(replay.audio.currentSeconds, 0)
        XCTAssertEqual(replay.display.shownSeconds.suffix(2), [10, 25])
        try await lookAtTheRecording(replay)
        try await waitUntil("the replay looked again") { replay.clock.pendingSleepCount == 1 }
        XCTAssertEqual(replay.model.elapsedSeconds, 25, "The recording playing on does not pull the slider back.")
        replay.model.scrubbingDidChange(isScrubbing: false)
        XCTAssertEqual(replay.audio.currentSeconds, 25)
        XCTAssertTrue(replay.model.isPlaying)
        replay.model.close()
    }

    // MARK: Following

    func testThePagesStayWhereThePersonScrolledUntilAskedToFollow() async throws {
        let replay = try await openedReplay()
        replay.model.play()
        replay.display.actions.personScrolled()
        XCTAssertFalse(replay.model.followsWriting)
        try await advance(replay, to: 13)
        XCTAssertEqual(replay.display.followedPages, [0])
        XCTAssertEqual(replay.display.shownSeconds.last, 13, "The writing goes on appearing.")
        replay.model.followWritingAgain()
        XCTAssertEqual(replay.display.followedPages, [0, 2])
        replay.model.close()
    }

    // MARK: Closing

    func testClosingStopsTheRecordingAndGivesThePagesTheirInkBack() async throws {
        let replay = try await openedReplay()
        replay.model.play()
        replay.model.close()
        XCTAssertFalse(replay.model.isOpen)
        XCTAssertFalse(replay.audio.isPlaying)
        XCTAssertTrue(replay.display.hasStopped)
        try await waitUntil("nothing runs once it is closed") { replay.clock.pendingSleepCount == 0 }
    }

    func testAnEditOfThePDFClosesItAndTheSaveItMadeDoesNot() async throws {
        let replay = try await openedReplay()
        replay.model.documentDidChange(to: replay.session.changeVersion)
        XCTAssertTrue(replay.model.isOpen)
        try replay.session.apply(.rotate(page: 1, clockwise: true))
        replay.model.documentDidChange(to: replay.session.changeVersion)
        XCTAssertFalse(replay.model.isOpen)
        XCTAssertTrue(replay.display.hasStopped)
    }

    func testUnsavedEditsAreSavedBeforeTheReplayReadsTheFile() async throws {
        let vault = try TemporaryVault.make(prefix: "InkReplayModel", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        let made = Made(), model = model(clock: ManualClock(), made: made)
        await model.findRecordings(in: session)
        try session.apply(.rotate(page: 1, clockwise: true))
        model.open(try XCTUnwrap(model.recordings.first), in: session, view: PDFView(), vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { model.phase == .ready }
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(PDFDocument(url: session.location)?.page(at: 1)?.rotation, 90)
        model.close()
    }

    // MARK: The recording's file

    func testARecordingOnlyBesideThePDFIsFoundAndAMissingOneIsSaid() async throws {
        let vault = try TemporaryVault.make(prefix: "InkReplayModel", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        let made = Made(), model = model(clock: ManualClock(), made: made)
        await model.findRecordings(in: session)
        let recording = try XCTUnwrap(model.recordings.first)
        model.open(recording, in: session, view: PDFView(), vaultRoot: nil)
        try await waitUntil("the recording beside the PDF is found") { model.phase == .ready }
        try FileManager.default.removeItem(at: vault.location(of: "Optics - Lecture.m4a"))
        model.open(recording, in: session, view: PDFView(), vaultRoot: vault.root)
        try await waitUntil("the missing recording is said") { model.phase == .failed("“Optics - Lecture” was not found.") }
        XCTAssertEqual(made.display?.hasStopped, true)
        model.close()
        XCTAssertFalse(model.isOpen)
    }

    func testAFileThatCannotBePlayedIsSaid() async throws {
        let vault = try TemporaryVault.make(prefix: "InkReplayModel", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        let made = Made(), model = model(clock: ManualClock(), made: made, length: nil)
        await model.findRecordings(in: session)
        model.open(try XCTUnwrap(model.recordings.first), in: session, view: PDFView(), vaultRoot: vault.root)
        try await waitUntil("it is said") { model.phase == .failed("“Optics - Lecture” can't be played.") }
        XCTAssertNil(made.display, "The pages keep their own ink.")
    }
}
