import XCTest
import AVFoundation
import GraphiteCore
@testable import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// One recording and one Read Aloud at a time across the windows of a process: the device
/// has one microphone, one audio output and one Now Playing entry. Starting one in a second
/// window says where the first is running.
@MainActor
final class OneActivityAcrossWindowsTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
        processServices.preferences.setEnabled(.readAloud, true)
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

    func testReadAloudStartedInASecondWindowSaysWhereTheFirstReads() async throws {
        let vault = try makeVault(named: "ReadingVault")
        let firstWindow = try await makeWindow(on: vault)
        let secondWindow = try await makeWindow(on: vault)
        let firstReader = try XCTUnwrap(firstWindow.readAloud)
        let secondReader = try XCTUnwrap(secondWindow.readAloud)
        XCTAssertNotIdentical(firstReader, secondReader, "Each window has its own controls.")

        firstReader.readMarkdown("A note to read.", path: try VaultPath("Note.md"))
        secondReader.readMarkdown("A note to read.", path: try VaultPath("Note.md"))

        XCTAssertTrue(firstReader.isReading)
        XCTAssertFalse(secondReader.isReading)
        XCTAssertEqual(secondReader.errorMessage, OtherWindowActivity.readingAloud(windowName: firstWindow.windowName).errorDescription)
        XCTAssertTrue(secondReader.errorMessage?.contains(firstWindow.title) == true, "The message names the window.")

        firstReader.clear()
        secondReader.readMarkdown("A note to read.", path: try VaultPath("Note.md"))

        XCTAssertTrue(secondReader.isReading, "Once the first window stops, the second may read.")
        XCTAssertNil(secondReader.errorMessage)
    }

    func testARecordingInOneWindowRefusesARecordingAndReadAloudInAnother() async throws {
        let firstWindow = try await makeWindow(on: try makeVault(named: "LectureVault"))
        let secondWindow = try await makeWindow(on: try makeVault(named: "OtherVault"))
        let recordingFolder = try TemporaryVault.make(prefix: "Recording", for: self).root
        firstWindow.recording.adoptRecording(at: recordingFolder.appendingPathComponent("recording.m4a"),
                                             destination: recordingFolder.appendingPathComponent("Lecture.m4a"), state: .recording)

        XCTAssertTrue(secondWindow.isRecordingInAnyWindow)
        await secondWindow.startRecording()

        XCTAssertEqual(secondWindow.recording.state, .idle)
        XCTAssertEqual(secondWindow.errorMessage, OtherWindowActivity.recording(windowName: firstWindow.windowName).errorDescription)
        let secondReader = try XCTUnwrap(secondWindow.readAloud)
        secondReader.readMarkdown("A note to read.", path: try VaultPath("Note.md"))
        XCTAssertFalse(secondReader.isReading)
        XCTAssertEqual(secondReader.errorMessage, OtherWindowActivity.recording(windowName: firstWindow.windowName).errorDescription)
    }

    func testAClosedWindowNoLongerHoldsWhatItRan() async throws {
        let vault = try makeVault(named: "ClosingVault")
        let firstWindow = try await makeWindow(on: vault)
        let secondWindow = try await makeWindow(on: vault)
        try XCTUnwrap(firstWindow.readAloud).readMarkdown("A note to read.", path: try VaultPath("Note.md"))

        firstWindow.windowDidClose()
        XCTAssertFalse(try XCTUnwrap(firstWindow.readAloud).isReading, "No control is left to stop a closed window's reading.")
        let secondReader = try XCTUnwrap(secondWindow.readAloud)
        secondReader.readMarkdown("A note to read.", path: try VaultPath("Note.md"))

        XCTAssertTrue(secondReader.isReading)
        XCTAssertEqual(processServices.openWindows.all.count, 1)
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

    func testARecordingThatCannotBeSavedAsItsWindowClosesIsSaidInAnotherWindow() async throws {
        let vault = try makeVault(named: "RecordingVault")
        let window = try await makeWindow(on: vault)
        // Not a recording that can be read, so it cannot be saved as one.
        let damagedRecording = try TemporaryVault.make(prefix: "Recording", for: self).root.appendingPathComponent("recording.m4a")
        try Data("not audio".utf8).write(to: damagedRecording)
        window.recording.finalizationTimeout = .zero
        window.recording.adoptRecording(at: damagedRecording, destination: vault.appendingPathComponent("Lecture.m4a"), state: .recording)

        let outcome = await window.saveBeforeWindowCloses()

        XCTAssertEqual(window.recording.recoveryURL, damagedRecording)
        XCTAssertTrue(FileManager.default.fileExists(atPath: damagedRecording.path), "What was recorded is kept.")
        let problem = GraphiteWindowScene.closingProblem(copied: outcome.copied, notCopied: outcome.notCopied,
                                                         keepsUnsavedRecording: window.recording.recoveryURL != nil)
        XCTAssertEqual(problem?.contains("recording"), true, problem ?? "Nothing is said.")
        XCTAssertNil(GraphiteWindowScene.closingProblem(copied: [], notCopied: [], keepsUnsavedRecording: false))
    }
}
