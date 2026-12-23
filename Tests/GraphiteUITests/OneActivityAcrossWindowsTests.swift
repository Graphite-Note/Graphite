import XCTest
import AVFoundation
import GraphiteCore
@testable import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// One recording at a time across the windows of a process: the device has one microphone. Starting one in a second
/// window says where the first is running.
@MainActor
final class OneActivityAcrossWindowsTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    private func makeWindow(on vault: URL) async throws -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        return window
    }

    private func makeVault(named name: String) throws -> URL {
        let vault = try TemporaryVault.make(prefix: name, for: self).root
        try Data("A note to read.".utf8).write(to: vault.appendingPathComponent("Note.md"))
        return vault.resolvingSymlinksInPath()
    }

    func testARecordingInOneWindowRefusesARecordingInAnother() async throws {
        let firstWindow = try await makeWindow(on: try makeVault(named: "LectureVault"))
        let secondWindow = try await makeWindow(on: try makeVault(named: "OtherVault"))
        let recordingFolder = try TemporaryVault.make(prefix: "Recording", for: self).root
        firstWindow.recording.adoptRecording(at: recordingFolder.appendingPathComponent("recording.m4a"),
                                             destination: recordingFolder.appendingPathComponent("Lecture.m4a"), state: .recording)

        XCTAssertTrue(secondWindow.isRecordingInAnyWindow)
        await secondWindow.startRecording()

        XCTAssertEqual(secondWindow.recording.state, .idle)
        XCTAssertEqual(secondWindow.errorMessage, OtherWindowActivity.recording(windowName: firstWindow.windowName).errorDescription)
    }

    func testAClosedWindowIsNoLongerAmongTheOpenOnes() async throws {
        let vault = try makeVault(named: "ClosingVault")
        let firstWindow = try await makeWindow(on: vault)
        let secondWindow = try await makeWindow(on: vault)
        XCTAssertEqual(processServices.openWindows.all.count, 2)

        firstWindow.windowDidClose()

        XCTAssertEqual(processServices.openWindows.all.count, 1)
        XCTAssertTrue(processServices.openWindows.all.first === secondWindow.openWindow)
    }

    /// Half a second of a quiet tone, written to a file and never played.
    private func makeRecordedTone(in folder: URL) throws -> URL {
        let location = folder.appendingPathComponent("recording.m4a")
        let file = try AVAudioFile(forWriting: location, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        let frameCount = AVAudioFrameCount(22_050)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount))
        buffer.frameLength = frameCount
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<Int(frameCount) { samples[frame] = sin(Float(frame) * 0.06) * 0.2 }
        try file.write(from: buffer)
        file.close()
        return location
    }

    func testAWindowClosedDuringARecordingSavesItIntoTheVault() async throws {
        let vault = try makeVault(named: "RecordingVault")
        let window = try await makeWindow(on: vault)
        let recordedTone = try makeRecordedTone(in: try TemporaryVault.make(prefix: "Recording", for: self).root)
        let destination = vault.appendingPathComponent("Lecture.m4a")
        window.recording.finalizationTimeout = .zero
        window.recording.adoptRecording(at: recordedTone, destination: destination, state: .recording)

        _ = await window.saveBeforeWindowCloses()
        window.windowDidClose()

        XCTAssertEqual(window.recording.state, .idle)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordedTone.path), "It no longer waits to be offered as unfinished.")
    }
}
