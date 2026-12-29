/**
 * File: WorkspaceRecordingShortcutsTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Start Recording records in a new note or the one named, whatever was not found, and says what kept it from
 *              recording; Stop Recording answers with the file it saved, embedded in the note it was started from.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import AVFAudio
import CoreMedia
import XCTest
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

/// A camera and microphone that start and deliver nothing, so a recording begins without the machine's.
private final class CaptureSourceWithoutHardware: VideoCaptureSource, @unchecked Sendable {
    func start(camera: CameraPosition, deliveringOn deliveryQueue: DispatchQueue,
               samples: @escaping @Sendable (CMSampleBuffer, CaptureMediaKind) -> Void,
               events: @escaping @Sendable (VideoCaptureEvent) -> Void) async throws {}
    func availableCameras() async -> [CameraPosition] { [.back] }
    func switchCamera(to camera: CameraPosition) async throws {}
    func resumeAfterInterruption() async throws {}
    func stop() async {}
}

/// The recordings are videos of a source that makes no frames: an audio recording would open the machine's microphone. What
/// is tested, the note, its place and the answers, is the same for both.
@MainActor
final class WorkspaceRecordingShortcutsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func prepare(_ workspace: WorkspaceModel) throws {
        let recoveryFolder = try TemporaryVault.make(prefix: "RecordingShortcutRecovery", for: self).root
        workspace.recording.recoveryFolderLocation = { recoveryFolder }
        workspace.recording.makeVideoCaptureSource = { CaptureSourceWithoutHardware() }
        workspace.recording.requestMicrophoneAccess = { false }
        workspace.recording.isMicrophoneRestricted = { false }
    }

    private func openedWorkspace(files: [String: String]) async throws -> WorkspaceModel {
        let workspace = try await testBed.openedWorkspace(files: files).workspace
        try prepare(workspace)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished }
        return workspace
    }

    /// Half a second of silence, written to a file and never played, as the recording under way of `note`. The start refused
    /// for want of a microphone leaves the note chosen; the file takes the recorder's place.
    private func recordSilence(as name: String, in note: String, of workspace: WorkspaceModel) async throws {
        let refusal = await failure { try await workspace.startRecordingNote(RecordingNoteRequest(note: note)) }
        guard case .microphoneUnavailable? = refusal else { return XCTFail("\(String(describing: refusal))") }
        XCTAssertEqual(workspace.recordingOrigin.note?.stem, note)
        let recording = try TemporaryVault.make(prefix: "Recording", for: self).root.appendingPathComponent("recording.m4a")
        let file = try AVAudioFile(forWriting: recording, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 22_050))
        buffer.frameLength = 22_050
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<22_050 { samples[frame] = 0 }
        try file.write(from: buffer)
        file.close()
        workspace.recording.finalizationTimeout = .zero
        let destination = try XCTUnwrap(workspace.folderAccess?.root).appendingPathComponent(name)
        workspace.recording.adoptRecording(at: recording, destination: destination, state: .recording)
    }

    /// The note's text: as it is open, else as its file holds it, once another note took its tab.
    private func text(of note: String, in workspace: WorkspaceModel) throws -> String {
        let path = try VaultPath(note)
        if let session = workspace.openMarkdownSession(at: path) { return session.text }
        return try String(contentsOf: try path.url(in: try XCTUnwrap(workspace.folderAccess?.root)), encoding: .utf8)
    }

    private func failure(of action: () async throws -> Void) async -> RecordingShortcutFailure? {
        do { try await action() } catch { return error as? RecordingShortcutFailure }
        return nil
    }

    func testAVaultWithoutFoldersGetsANewNoteAndTheRecordingInIt() async throws {
        let workspace = try await openedWorkspace(files: [:])
        try await workspace.startRecordingNote(RecordingNoteRequest(), kind: .video)
        XCTAssertEqual(workspace.recording.state, .recording)
        XCTAssertEqual(workspace.recordingOrigin.note, try VaultPath("Untitled.md"))
        XCTAssertEqual(workspace.selection, try VaultPath("Untitled.md"))
        XCTAssertNil(workspace.notice)
    }

    func testANameAlreadyTakenGetsANumberAndOneNoFileCanHaveIsMadeSafe() async throws {
        let workspace = try await openedWorkspace(files: ["Interview.md": "Earlier words."])
        try await workspace.startRecordingNote(RecordingNoteRequest(name: "Interview"), kind: .video)
        let note = try XCTUnwrap(workspace.recordingOrigin.note)
        XCTAssertNotEqual(note.name, "Interview.md")
        XCTAssertTrue(note.name.hasPrefix("Interview"), note.name)

        let otherWorkspace = try await openedWorkspace(files: [:])
        try await otherWorkspace.startRecordingNote(RecordingNoteRequest(name: "Dana / budget: 2027"), kind: .video)
        XCTAssertEqual(otherWorkspace.recordingOrigin.note, try VaultPath("Dana budget 2027.md"))
    }

    func testAnExistingNoteAndAFileBesideIt() async throws {
        let workspace = try await openedWorkspace(files: ["Meetings/Budget.md": "Agenda", "Plan.md": "Plan"])
        try await workspace.startRecordingNote(RecordingNoteRequest(note: "Budget", file: "Plan"), kind: .video)
        XCTAssertEqual(workspace.recordingOrigin.note, try VaultPath("Meetings/Budget.md"))
        XCTAssertEqual(workspace.selection, try VaultPath("Meetings/Budget.md"), "The note keeps the keyboard.")
        XCTAssertNotNil(workspace.layout.tabID(showing: try VaultPath("Plan.md")))
        XCTAssertNil(workspace.notice)
    }

    func testWhatIsNotFoundIsSaidAndTheRecordingRuns() async throws {
        let workspace = try await openedWorkspace(files: [:])
        try await workspace.startRecordingNote(RecordingNoteRequest(note: "Meetings/Budget", file: "Slides.pdf"), kind: .video)
        XCTAssertEqual(workspace.recording.state, .recording)
        XCTAssertEqual(workspace.recordingOrigin.note, try VaultPath("Budget.md"), "A new note takes the missing one's name.")
        XCTAssertEqual(workspace.notice, "“Meetings/Budget” is not in this vault. “Slides.pdf” is not in this vault.")
    }

    func testARunningRecordingIsNotTouched() async throws {
        let workspace = try await openedWorkspace(files: ["Note.md": ""])
        try await workspace.startRecordingNote(RecordingNoteRequest(note: "Note"), kind: .video)
        let destination = workspace.recording.destination
        let problem = await failure { try await workspace.startRecordingNote(RecordingNoteRequest(name: "Other"), kind: .video) }
        guard case .alreadyRecording? = problem else { return XCTFail("\(String(describing: problem))") }
        XCTAssertEqual(workspace.recording.destination, destination)
        XCTAssertEqual(workspace.selection, try VaultPath("Note.md"), "No note was made for the second one.")
    }

    func testStopNamesTheFileAndSavesTheNoteWithItsEmbed() async throws {
        let workspace = try await openedWorkspace(files: ["Note.md": "Agenda"])
        try await recordSilence(as: "Talk.m4a", in: "Note", of: workspace)
        let saved = try await workspace.stopRecordingByShortcut()
        XCTAssertEqual(saved, "Talk.m4a")
        let noteLocation = try XCTUnwrap(workspace.folderAccess?.root).appendingPathComponent("Note.md")
        let savedText = try String(contentsOf: noteLocation, encoding: .utf8)
        XCTAssertTrue(savedText.contains("Agenda"), savedText)
        XCTAssertTrue(savedText.contains("Talk.m4a"), "The note is on disk with the embed: \(savedText)")
    }

    /// The microphone's question is still open when Stop comes: the recording saved before is not named, nor embedded again.
    func testStopWhileAStartWaitsForTheMicrophoneSavesNothing() async throws {
        let workspace = try await openedWorkspace(files: ["First.md": "", "Second.md": ""])
        try await recordSilence(as: "Earlier.m4a", in: "First", of: workspace)
        _ = try await workspace.stopRecordingByShortcut()

        let (question, answered) = AsyncStream.makeStream(of: Void.self)
        workspace.recording.requestMicrophoneAccess = {
            for await _ in question {}
            return false
        }
        let start = Task { await failure { try await workspace.startRecordingNote(RecordingNoteRequest(note: "Second")) } }
        try await waitUntil("the microphone is asked for") { workspace.recording.state == .requestingPermission }
        let problem = await failure { _ = try await workspace.stopRecordingByShortcut() }
        XCTAssertEqual(problem, .startCancelled)
        XCTAssertEqual(workspace.recording.state, .idle)
        answered.finish()
        guard case .notStarted? = await start.value else { return XCTFail("Nothing records.") }
        XCTAssertFalse(try text(of: "Second.md", in: workspace).contains("Earlier.m4a"))
    }

    /// The view of a window that was in the background tells of a recording again once it is on screen.
    func testALateReportOfOneRecordingLeavesTheNextOneItsNote() async throws {
        let workspace = try await openedWorkspace(files: ["First.md": "", "Second.md": ""])
        try await recordSilence(as: "Earlier.m4a", in: "First", of: workspace)
        _ = try await workspace.stopRecordingByShortcut()
        let earlierRecording = try XCTUnwrap(workspace.recording.lastCompletedURL)

        try await workspace.startRecordingNote(RecordingNoteRequest(note: "Second"), kind: .video)
        await workspace.recordingDidFinish(at: earlierRecording)
        XCTAssertEqual(workspace.recordingOrigin.note, try VaultPath("Second.md"))
        XCTAssertNotNil(workspace.recordingOrigin.vault)
        XCTAssertFalse(try text(of: "Second.md", in: workspace).contains("Earlier.m4a"))
        let embedCount = try text(of: "First.md", in: workspace).components(separatedBy: "Earlier.m4a").count - 1
        XCTAssertEqual(embedCount, 1)
    }

    func testWithoutTheMicrophoneTheNoteStaysAndTheAnswerSaysWhy() async throws {
        let workspace = try await openedWorkspace(files: [:])
        let problem = await failure { try await workspace.startRecordingNote(RecordingNoteRequest(name: "Interview")) }
        guard case .microphoneUnavailable(let reason)? = problem else { return XCTFail("\(String(describing: problem))") }
        XCTAssertTrue(reason.contains("Microphone access"), reason)
        XCTAssertEqual(workspace.selection, try VaultPath("Interview.md"))
    }

    func testWithoutAVaultOrTheCorePluginNothingIsMade() async throws {
        let closedWorkspace = try testBed.isolatedDevice().makeWorkspace()
        try prepare(closedWorkspace)
        var problem = await failure { try await closedWorkspace.startRecordingNote(RecordingNoteRequest(), kind: .video) }
        XCTAssertEqual(problem, .noVault)
        let workspace = try await openedWorkspace(files: [:])
        workspace.setCorePluginEnabled(.audioRecorder, false)
        problem = await failure { try await workspace.startRecordingNote(RecordingNoteRequest(), kind: .video) }
        XCTAssertEqual(problem, .audioRecorderTurnedOff)
        XCTAssertNil(workspace.selection)
        problem = await failure { _ = try await workspace.stopRecordingByShortcut() }
        XCTAssertEqual(problem, .notRecording)
    }

    /// A window has settled once its first vault opening has ended, with or without a vault.
    func testAWindowTellsTheShortcutsOnceItsVaultIsOpen() async throws {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        XCTAssertFalse(workspace.openWindow.hasSettled)
        await workspace.restoreVault()
        XCTAssertTrue(workspace.openWindow.hasSettled)
        XCTAssertNotNil(workspace.openWindow.recordingCommands)
    }
}
