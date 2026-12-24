/**
 * File: DrawingReplayTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A drawing's writing cut into the strips a replay shows and the parts it follows, and the replay of a drawing, with a recording without sound.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import PencilKit
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class DrawingReplayTests: XCTestCase {
    private static let canvasWidth = 400.0
    private let lecture = InkRecording(address: "obsidian://open?vault=Studies&file=Lecture.m4a", start: InkReplayTestNotebook.recordingStart,
                                       lengthSeconds: InkReplayTestNotebook.recordingSeconds)

    /// Writing at the top at 5 seconds, far below at 12, at the top again at 20, and a stroke from before the recording.
    private var drawing: PKDrawing {
        PKDrawing(strokes: [InkReplayTestNotebook.stroke(y: 40, at: 5), InkReplayTestNotebook.stroke(y: 1_250, at: 12),
                            InkReplayTestNotebook.stroke(y: 60, at: 20), InkReplayTestNotebook.stroke(y: 700, at: nil)])
    }

    private func ink(_ drawing: PKDrawing) -> DrawingReplayInk { DrawingReplayInk(drawing: drawing, recording: lecture, canvasWidth: Self.canvasWidth) }

    // MARK: Strips and parts

    func testTheWritingIsFollowedByPartsOfAQuarterOfTheWidth() {
        let parts = ink(drawing).parts
        XCTAssertEqual(parts.map { part in part.strokeDates.map { date in (date - lecture.start).rounded() } }, [[5, 20], [12]])
        XCTAssertTrue(parts[0].region.contains(CGPoint(x: 100, y: 50)))
        XCTAssertTrue(parts[1].region.contains(CGPoint(x: 100, y: 1_250)))
        XCTAssertEqual(ink(PKDrawing()).parts, [])
    }

    func testAStripHasItsStrokesFromItsTopAndNoneWithoutWritingFromTheRecording() throws {
        let ink = ink(drawing)
        XCTAssertEqual(ink.strips(in: CGRect(x: 0, y: 390, width: 400, height: 500)), 0...2)
        let first = try XCTUnwrap(ink.ink(ofStrip: 0))
        XCTAssertEqual(first.strokes.count, 2)
        XCTAssertEqual(first.pageSize, CGSize(width: 400, height: 400))
        XCTAssertNil(ink.ink(ofStrip: 1), "Only a stroke from before the recording: the canvas shows it.")
        let last = try XCTUnwrap(ink.ink(ofStrip: 3))
        XCTAssertEqual(last.strokeBounds[0].midY, 50, accuracy: 6, "1250 points down the drawing, 50 down the strip.")
        XCTAssertEqual(try XCTUnwrap(last.times.secondsByStroke.first??.rounded()), 12)
        XCTAssertNil(ink.ink(ofStrip: 900))
    }

    func testAStrokeOverAnEdgeIsInBothStrips() throws {
        let ink = ink(PKDrawing(strokes: [InkReplayTestNotebook.stroke(y: 400, at: 5)]))
        XCTAssertEqual(try XCTUnwrap(ink.ink(ofStrip: 0)).strokes.count, 1)
        XCTAssertEqual(try XCTUnwrap(ink.ink(ofStrip: 1)).strokes.count, 1)
    }

    // MARK: The player

    /// What the model made, which it alone holds.
    private final class Made {
        var audio: SilentReplayAudio?
        var display: NotedReplayDisplay?
    }

    private func model(clock: ManualClock = ManualClock(), made: Made) -> InkReplayModel {
        InkReplayModel(clock: clock, makeAudio: { _ in
            let audio = SilentReplayAudio(length: InkReplayTestNotebook.recordingSeconds)
            made.audio = audio
            return audio
        })
    }

    private func open(_ recording: InkRecording, among recordings: [InkRecording], in model: InkReplayModel, made: Made, fileLocation: URL?, vaultRoot: URL?) {
        model.open(recording, among: recordings, in: (drawing, Self.canvasWidth, 7), fileLocation: fileLocation, vaultRoot: vaultRoot) { _, actions in
            let display = NotedReplayDisplay(actions: actions)
            made.display = display
            return display
        }
    }

    func testADrawingThatWasNeverSavedReplaysAndFollowsItsWriting() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingReplay", for: self)
        try vault.writeFile("Lecture.m4a", text: "no sound")
        let other = InkRecording(address: "obsidian://open?vault=Studies&file=Other.m4a", start: lecture.start + 1_000, lengthSeconds: 60)
        let made = Made(), model = model(made: made)
        await model.findRecordings(among: [lecture, other], in: drawing)
        XCTAssertEqual(model.recordings, [lecture], "Only what a stroke was written during is offered.")
        open(lecture, among: [lecture, other], in: model, made: made, fileLocation: nil, vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { model.phase == .ready }
        XCTAssertEqual(model.recordings, [lecture])
        let display = try XCTUnwrap(made.display)
        XCTAssertEqual(display.shownSeconds, [0])

        model.seek(to: 6)
        model.seek(to: 13)
        model.seek(to: 21)
        XCTAssertEqual(display.followedPages, [0, 1, 0], "Down to the writing at 12 seconds and back up.")
        XCTAssertEqual(made.audio?.isPlaying, false)

        model.documentDidChange(to: 7)
        XCTAssertTrue(model.isOpen)
        model.documentDidChange(to: 8)
        XCTAssertFalse(model.isOpen, "The drawing was drawn on, or a step undone.")
        XCTAssertTrue(display.hasStopped)
    }

    func testTheRecordingBesideTheDrawingIsFoundAndAMissingOneIsSaid() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingReplay", for: self)
        try vault.writeFile("Course/Lecture.m4a", text: "no sound")
        let made = Made(), model = model(made: made)
        open(lecture, among: [lecture], in: model, made: made, fileLocation: vault.location(of: "Course/Sketch.png"), vaultRoot: vault.root)
        try await waitUntil("the recording beside the drawing is found") { model.phase == .ready }
        model.close()
        open(lecture, among: [lecture], in: model, made: made, fileLocation: nil, vaultRoot: vault.root)
        try await waitUntil("the missing recording is said") { model.phase == .failed("“Lecture” was not found.") }
        model.close()
    }

    func testWritingTakenBackIsNoLongerOffered() async {
        let model = model(made: Made())
        await model.findRecordings(among: [lecture], in: drawing)
        await model.findRecordings(among: [lecture], in: PKDrawing(strokes: [InkReplayTestNotebook.stroke(y: 700, at: nil)]))
        XCTAssertEqual(model.recordings, [])
    }
}
