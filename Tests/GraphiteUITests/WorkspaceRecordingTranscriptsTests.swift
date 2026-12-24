/**
 * File: WorkspaceRecordingTranscriptsTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A window writes a recording's transcript beside it, keeps an earlier one, and starts one after Stop when chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport

/// The recordings are files of a few letters: the transcriber of the test's device never opens them.
@MainActor
final class WorkspaceRecordingTranscriptsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func openedWorkspace(files: [String: String]) async throws -> (workspace: WorkspaceModel, vault: URL) {
        let opened = try await testBed.openedWorkspace(files: files)
        opened.workspace.setCorePluginEnabled(.recordingTranscripts, true)
        opened.workspace.processServices.recordingTranscriptPreferences.language = "en_US"
        return opened
    }

    private func transcribe(_ rawPath: String, in workspace: WorkspaceModel) async throws {
        let transcripts = try XCTUnwrap(workspace.shownRecordingTranscripts)
        transcripts.transcribe(.init(recording: try VaultPath(rawPath)))
        try await waitUntil("the transcript ends") { !transcripts.isWorking }
    }

    func testTheTranscriptIsANoteBesideTheRecordingWithLinksToItsTimes() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Audio/Dana.m4a": "sound", "Notes.md": ""])
        let transcriber = try testBed.isolatedDevice().recordingTranscriber
        await transcriber.setPhrases([TimedSpeechPhrase(parts: [TimedSpeechPart(text: "Good", startSeconds: 0.2, endSeconds: 0.5),
                                                                TimedSpeechPart(text: " morning.", startSeconds: 0.5, endSeconds: 1)]),
                                      TimedSpeechPhrase(parts: [TimedSpeechPart(text: "The budget.", startSeconds: 83.4, endSeconds: 85)])])
        try await transcribe("Audio/Dana.m4a", in: workspace)
        let text = try testBed.text(of: "Audio/Dana Transcript.md", in: vault)
        XCTAssertTrue(text.hasPrefix("![["), text)
        XCTAssertTrue(text.contains("speech recognition in English"), text)
        XCTAssertTrue(text.contains("#t=0|0:00]] Good morning.\n\n"), text)
        XCTAssertTrue(text.hasSuffix("#t=83|1:23]] The budget.\n"), text)
        let path = try VaultPath("Audio/Dana Transcript.md")
        XCTAssertEqual(workspace.shownRecordingTranscripts?.current?.stage, .saved(path))
        try await waitUntil("the transcript is found by a search") {
            try await workspace.index?.search("budget").results.contains { result in result.path == path } == true
        }
    }

    func testAnEarlierTranscriptIsNeverOverwritten() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Dana.m4a": "sound", "Dana Transcript.md": "Corrected by hand."])
        try await transcribe("Dana.m4a", in: workspace)
        XCTAssertEqual(try testBed.text(of: "Dana Transcript.md", in: vault), "Corrected by hand.")
        guard case .saved(let note)? = workspace.shownRecordingTranscripts?.current?.stage else { return XCTFail("No transcript was saved.") }
        XCTAssertNotEqual(note.name, "Dana Transcript.md")
        XCTAssertTrue(try testBed.text(of: note.rawValue, in: vault).contains("Hello."))
    }

    func testStopStartsATranscriptOnlyWhenChosenAndWithThePluginOn() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Earlier.m4a": "sound", "Dana.m4a": "sound", "Later.m4a": "sound"])
        let preferences = workspace.processServices.recordingTranscriptPreferences
        await workspace.recordingDidFinish(at: vault.appendingPathComponent("Earlier.m4a"))
        XCTAssertNil(workspace.shownRecordingTranscripts?.current, "Off until it is chosen in Settings.")

        preferences.transcribesAfterStop = true
        await workspace.recordingDidFinish(at: vault.appendingPathComponent("Dana.m4a"))
        let transcripts = try XCTUnwrap(workspace.shownRecordingTranscripts)
        try await waitUntil("the transcript ends") { transcripts.current != nil && !transcripts.isWorking }
        XCTAssertEqual(transcripts.current?.stage, .saved(try VaultPath("Dana Transcript.md")))
        await workspace.recordingDidFinish(at: vault.appendingPathComponent("Dana.m4a"))
        XCTAssertFalse(transcripts.isWorking, "Reported twice, by the window and the view in it, it is transcribed once.")

        workspace.setCorePluginEnabled(.recordingTranscripts, false)
        XCTAssertNil(workspace.shownRecordingTranscripts)
        XCTAssertNil(workspace.transcribeRecordingAction)
        await workspace.recordingDidFinish(at: vault.appendingPathComponent("Later.m4a"))
        XCTAssertNil(transcripts.current)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Later Transcript.md").path))
    }

    func testTheVaultIsNotLeftWhileATranscriptIsWrittenAndTurningThePluginOffStopsIt() async throws {
        let (workspace, _) = try await openedWorkspace(files: ["Dana.m4a": "sound"])
        let transcriber = try testBed.isolatedDevice().recordingTranscriber
        await transcriber.holdCalls()
        let transcripts = try XCTUnwrap(workspace.shownRecordingTranscripts)
        transcripts.transcribe(.init(recording: try VaultPath("Dana.m4a")))
        try await waitUntil("the recording is read") { await transcriber.isHoldingACall }
        let otherVault = try testBed.makeVault(files: ["Other.md": ""])
        do {
            try await workspace.openFolderAsVault(otherVault)
            XCTFail("The vault was left during a transcript.")
        } catch {
            XCTAssertEqual(error as? VaultSwitchRefusal, .transcriptIsRunning)
        }
        workspace.setCorePluginEnabled(.recordingTranscripts, false)
        try await waitUntil("the recognition stops") { await transcriber.cancelledCallCount == 1 }
        try await workspace.openFolderAsVault(otherVault)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, otherVault.lastPathComponent)
    }

    func testThePlayersMenuOpensTheSheetForItsRecording() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Audio/Dana.m4a": "sound"])
        let action = try XCTUnwrap(workspace.transcribeRecordingAction)
        XCTAssertEqual(action, workspace.transcribeRecordingAction, "Views that read it are not drawn again for the same window.")
        action.choose(vault.appendingPathComponent("Audio/Dana.m4a"))
        let recording = try VaultPath("Audio/Dana.m4a")
        XCTAssertEqual(workspace.shownRecordingTranscripts?.choosingRecording, recording)
        XCTAssertEqual(workspace.makeRecordingTranscriptSetup(for: recording)?.wantedLanguage, "en_US")
    }
}
