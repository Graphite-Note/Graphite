/**
 * File: RecordedWritingTestBed.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Windows that record from a made-up second on, for tests of the writing made meanwhile. The recordings are
 *              silent files made here; no microphone is opened and nothing is played.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import AVFoundation
import Foundation
import XCTest
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

@MainActor
struct RecordedWritingTestBed {
    let testCase: XCTestCase
    let testBed: WorkspaceModelTestBed

    /// The clock at `seconds` of the made-up recording.
    static func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: InkReplayTestNotebook.recordingStart + seconds) }

    /// Windows of one process, each with its vault open.
    func makeWindows(on vaults: [URL]) async throws -> [WorkspaceModel] {
        let processServices = try testBed.isolatedDevice().makeServices()
        var windows: [WorkspaceModel] = []
        for vault in vaults {
            let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
            try await window.openFolderAsVault(vault)
            windows.append(window)
        }
        return windows
    }

    /// A minute of silence, written to a file and never played.
    func makeSilence(in folder: URL, named name: String = "recording.m4a") throws -> URL {
        let location = folder.appendingPathComponent(name)
        let file = try AVAudioFile(forWriting: location, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        let frameCount = AVAudioFrameCount(44_100 * InkReplayTestNotebook.recordingSeconds)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount))
        buffer.frameLength = frameCount
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<Int(frameCount) { samples[frame] = 0 }
        try file.write(from: buffer)
        file.close()
        return location
    }

    /// The window records from the made-up recording's start on. The start itself is refused for want of a microphone, which
    /// leaves the vault chosen; the silent file takes the recorder's place.
    func record(as name: String = "Lecture.m4a", in window: WorkspaceModel) async throws {
        window.recording.requestMicrophoneAccess = { false }
        window.recording.isMicrophoneRestricted = { false }
        await window.startRecording()
        XCTAssertNotNil(window.recordingOrigin.vault)
        let media = try makeSilence(in: try TemporaryVault.make(prefix: "RecordedWritingRecovery", for: testCase).root)
        window.recording.writingLog.currentDate = { Self.date(0) }
        window.recording.finalizationTimeout = .zero
        let destination = try XCTUnwrap(window.folderAccess?.root).appendingPathComponent(name)
        window.recording.adoptRecording(at: media, destination: destination, state: .recording, manifest: RecordingRecoveryManifest(
            vaultIdentifier: window.currentVaultIdentifier, destinationPath: name, notePath: nil, startedAt: Self.date(0)))
    }

    func stopAndSave(in window: WorkspaceModel) async throws {
        await window.recording.stopAndSave()
        XCTAssertEqual(window.recording.state, .idle, window.recording.message ?? "")
        await window.recordingDidFinish(at: try XCTUnwrap(window.recording.lastCompletedURL))
    }
}
