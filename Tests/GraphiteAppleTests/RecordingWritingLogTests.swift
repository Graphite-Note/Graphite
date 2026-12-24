/**
 * File: RecordingWritingLogTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: What a recording under way remembers for the replay of its writing, in memory and in its recovery
 *              manifest, with a made-up clock, camera and sound: no microphone is opened and nothing is played.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

@MainActor
final class RecordingWritingLogTests: XCTestCase {
    private nonisolated static let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func manifest(_ destinationPath: String = "Lecture.mp4") -> RecordingRecoveryManifest {
        RecordingRecoveryManifest(vaultIdentifier: nil, destinationPath: destinationPath, notePath: nil, startedAt: Self.start)
    }

    /// A log of a recording whose file is in a temporary folder.
    private func startedLog() throws -> (log: RecordingWritingLog, media: URL) {
        let folder = try TemporaryVault.make(prefix: "RecordingWritingLog", for: self)
        let media = try folder.writeFile("recording.caf", text: "sound")
        let log = RecordingWritingLog()
        log.currentDate = { Self.start }
        log.begin(manifest(), at: media)
        log.stateChanged(from: .requestingPermission, to: .recording, fileSeconds: 0)
        return (log, media)
    }

    func testEachPDFIsNotedOnceAndIsInTheManifestAtOnce() async throws {
        let (log, media) = try startedLog()
        let location = URL(fileURLWithPath: "/Vault/Optics.pdf")
        var askedCount = 0
        for _ in 0..<3 {
            log.noteWriting(onPDFAt: location) { askedCount += 1; return try? VaultPath("Optics.pdf") } // A valid path.
        }
        log.noteWriting(onPDFAt: URL(fileURLWithPath: "/Elsewhere/Other.pdf")) { nil }
        XCTAssertEqual(askedCount, 1, "Asked at the first stroke only.")

        await log.waitUntilWritten()
        let stored = try XCTUnwrap(RecordingRecoveryFolder.manifest(for: media))
        XCTAssertEqual(stored.writtenPDFPaths, ["Optics.pdf"], "A PDF outside the vault is none of it.")
        XCTAssertEqual(stored.stretches?.stretches, [RecordingStretch(start: 700_000_000, fileSeconds: 0)])
        XCTAssertEqual(log.finish(), stored)
        XCTAssertNil(log.finish())
    }

    func testAPDFOrItsFolderRenamedIsFollowedAndItsOldNameCanBeAnotherPDF() throws {
        let (log, _) = try startedLog()
        let location = URL(fileURLWithPath: "/Vault/Course/Optics.pdf")
        log.noteWriting(onPDFAt: location) { try? VaultPath("Course/Optics.pdf") } // A valid path.
        log.followMove(from: try VaultPath("Course"), to: try VaultPath("Physics/Year 1"))
        log.noteWriting(onPDFAt: location) { try? VaultPath("Course/Optics.pdf") } // A valid path.
        XCTAssertEqual(log.finish()?.writtenPDFPaths, ["Physics/Year 1/Optics.pdf", "Course/Optics.pdf"])
    }

    /// A drawing can be a PDF file too, so it is kept apart from the PDFs.
    func testDrawingsAreNotedApartFromPDFsAndFollowedAsTheyMove() async throws {
        let (log, media) = try startedLog()
        log.noteWriting(onDrawingAt: URL(fileURLWithPath: "/Vault/Course/Sketch.pdf")) { try? VaultPath("Course/Sketch.pdf") } // A valid path.
        log.noteWriting(onDrawingAt: URL(fileURLWithPath: "/Vault/Course/Sketch.png")) { try? VaultPath("Course/Sketch.png") } // As above.
        log.noteWriting(onPDFAt: URL(fileURLWithPath: "/Vault/Course/Optics.pdf")) { try? VaultPath("Course/Optics.pdf") } // As above.
        log.followMove(from: try VaultPath("Course"), to: try VaultPath("Physics"))
        await log.waitUntilWritten()
        let stored = try XCTUnwrap(RecordingRecoveryFolder.manifest(for: media))
        XCTAssertEqual(stored.writtenDrawingPaths, ["Physics/Sketch.pdf", "Physics/Sketch.png"])
        XCTAssertEqual(stored.writtenPDFPaths, ["Physics/Optics.pdf"])
        XCTAssertEqual(log.finish(), stored)
    }

    func testNothingIsNotedWithoutARecording() throws {
        let log = RecordingWritingLog()
        log.noteWriting(onPDFAt: URL(fileURLWithPath: "/Vault/Optics.pdf")) { try? VaultPath("Optics.pdf") } // A valid path.
        log.stateChanged(from: .idle, to: .recording, fileSeconds: 0)
        XCTAssertNil(log.finish())
    }

    // MARK: The recorder

    private struct Recorder {
        let controller: RecordingController
        let source: SyntheticCaptureSource
        let vault: TemporaryVault
        /// The clock strokes are dated by.
        let setSeconds: (Double) -> Void
    }

    private final class SettableDate {
        var date = RecordingWritingLogTests.start
    }

    private func recorder() async throws -> Recorder {
        // The sound of a video written here opens the Mac's audio output in the iOS Simulator.
        try SimulatorAudio.requireNoAudioOutput(whichIs: "Writing and joining a recording's sound")
        let vault = try TemporaryVault.make(prefix: "RecordingWritingLog", for: self)
        let recoveryFolder = try vault.createFolder("Recovery")
        let source = SyntheticCaptureSource()
        let controller = RecordingController()
        controller.recoveryFolderLocation = { recoveryFolder }
        controller.makeVideoCaptureSource = { source }
        let clock = SettableDate()
        controller.writingLog.currentDate = { clock.date }
        await controller.startVideo(destination: vault.location(of: "Lecture.mp4"), manifest: manifest(), camera: .back)
        XCTAssertEqual(controller.state, .recording, controller.message ?? "")
        return Recorder(controller: controller, source: source, vault: vault,
                        setSeconds: { seconds in clock.date = Self.start.addingTimeInterval(seconds) })
    }

    /// The file leaves the pause out; writing made after it is at its place there all the same.
    func testAPausedRecordingKeepsWhereEachStretchIsInItsFile() async throws {
        let recorder = try await recorder()
        await recorder.source.deliver(seconds: 2)
        recorder.setSeconds(2)
        recorder.controller.pause()
        recorder.source.advanceClock(bySeconds: 600)
        recorder.setSeconds(602)
        recorder.controller.resume()
        try await waitUntil("it records again") { recorder.controller.state == .recording }
        await recorder.source.deliver(seconds: 3)
        recorder.setSeconds(605)
        recorder.controller.noteWriting(onPDFAt: recorder.vault.location(of: "Optics.pdf")) { try? VaultPath("Optics.pdf") } // A valid path.
        recorder.controller.stop()
        try await waitUntil("it is saved") { recorder.controller.state == .idle }

        let manifest = try XCTUnwrap(recorder.controller.lastCompletedManifest)
        XCTAssertEqual(manifest.writtenPDFPaths, ["Optics.pdf"])
        let recording = try XCTUnwrap(manifest.stretches?.inkRecording(address: "obsidian://open?vault=Studies&file=Lecture.mp4", lengthSeconds: 5))
        XCTAssertEqual(recording.spans.count, 2)
        XCTAssertEqual(try XCTUnwrap(recording.seconds(ofWritingAt: Self.start.addingTimeInterval(1))), 1, accuracy: 0.2)
        XCTAssertEqual(try XCTUnwrap(recording.seconds(ofWritingAt: Self.start.addingTimeInterval(300))), 2, accuracy: 0.2)
        XCTAssertEqual(try XCTUnwrap(recording.seconds(ofWritingAt: Self.start.addingTimeInterval(604))), 4, accuracy: 0.2)
        await recorder.controller.writingLog.waitUntilWritten()
        let left = try FileManager.default.contentsOfDirectory(atPath: recorder.vault.location(of: "Recovery").path)
        XCTAssertEqual(left, [], "The manifest went with the recording.")
    }

    func testAnInterruptionEndsAStretchAndGoingOnBeginsAnother() async throws {
        let recorder = try await recorder()
        await recorder.source.deliver(seconds: 1)
        recorder.setSeconds(1)
        await recorder.source.interrupt(.microphoneInUseByAnotherApplication)
        try await waitUntil("the call interrupts it") { recorder.controller.state == .interrupted }
        recorder.setSeconds(120)
        await recorder.source.endInterruption()
        try await waitUntil("it goes on") { recorder.controller.state == .recording }
        await recorder.controller.writingLog.waitUntilWritten()

        let media = try XCTUnwrap(recorder.controller.recoveryURL)
        let stretches = try XCTUnwrap(RecordingRecoveryFolder.manifest(for: media)?.stretches?.stretches)
        XCTAssertEqual(stretches.count, 2, "On disk already, should Graphite end now.")
        XCTAssertEqual(stretches.last?.start, 700_000_120)
        XCTAssertEqual(try XCTUnwrap(stretches.last?.fileSeconds), 1, accuracy: 0.2)
        recorder.controller.stop()
        try await waitUntil("it is saved") { recorder.controller.state == .idle }
    }

    func testADiscardedRecordingLeavesNothing() async throws {
        let folder = try TemporaryVault.make(prefix: "RecordingWritingLog", for: self)
        let media = try folder.writeFile("Recovery/recording.caf", text: "no sound")
        let controller = RecordingController()
        controller.adoptRecording(at: media, destination: folder.location(of: "Lecture.m4a"), state: .recording, manifest: manifest("Lecture.m4a"))
        controller.noteWriting(onPDFAt: folder.location(of: "Optics.pdf")) { try? VaultPath("Optics.pdf") } // A valid path.
        controller.stop()
        controller.abandonRecorder(reason: "Made up.")
        XCTAssertEqual(controller.state, .failed)
        controller.discardRecoveredRecording()
        await controller.writingLog.waitUntilWritten()

        XCTAssertEqual(controller.state, .idle)
        XCTAssertNil(controller.lastCompletedManifest)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.location(of: "Recovery").path), [])
    }
}
