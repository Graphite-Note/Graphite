/**
 * File: WorkspaceRecordingTimeLinksTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: A link to a time moves the player of the note that shows the recording, else of the tab it opens; nothing is played.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AVFoundation
import XCTest
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

/// Only the step before playing runs here: finding the player and moving it. The recording is ten seconds of silence.
@MainActor
final class WorkspaceRecordingTimeLinksTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func openedWorkspace(files: [String: String]) async throws -> WorkspaceModel {
        let vault = try testBed.makeVault(files: files)
        try writeSilence(to: vault.appendingPathComponent("Talk.wav"))
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    private func writeSilence(to location: URL) throws {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8_000, channels: 1, interleaved: true))
        let file = try AVAudioFile(forWriting: location, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 80_000))
        buffer.frameLength = 80_000
        try file.write(from: buffer)
    }

    private func assertMoves(_ playback: EmbeddedMediaPlayback?, to seconds: Double, line: UInt = #line) async throws {
        let player = try XCTUnwrap(playback, line: line).player
        try await waitUntil("the player is at \(seconds) s", line: line) { player.currentTime().seconds == seconds }
        XCTAssertEqual(player.rate, 0, "Only following the link plays.", line: line)
    }

    func testANoteThatShowsTheRecordingMovesItsOwnPlayer() async throws {
        let workspace = try await openedWorkspace(files: ["Note.md": "![[Talk.wav]]\n\n[[Talk.wav#t=4|0:04]] Words."])
        try await testBed.open("Note.md", in: workspace)
        let note = try VaultPath("Note.md"), recording = try VaultPath("Talk.wav")
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: note))
        session.viewMode = .reading
        let players = await workspace.playersShowing(recording, in: note)
        XCTAssertTrue(players === session.mediaPlayers)
        let playback = await workspace.seek(recording, to: MediaTimeFragment(seconds: 4), in: session.mediaPlayers)
        XCTAssertTrue(playback.map(session.mediaPlayers.isKept) == true, "The embed takes this player up.")
        try await assertMoves(playback, to: 4)

        session.viewMode = .source
        let playersInSource = await workspace.playersShowing(recording, in: note)
        XCTAssertNil(playersInSource, "Source shows no player.")
    }

    func testANoteThatOnlyLinksToTheRecordingOpensItInATab() async throws {
        let workspace = try await openedWorkspace(files: ["Note.md": "[[Talk.wav#t=4|0:04]] and ![[Other.wav]]"])
        try await testBed.open("Note.md", in: workspace)
        let recording = try VaultPath("Talk.wav")
        let players = await workspace.playersShowing(recording, in: try VaultPath("Note.md"))
        XCTAssertNil(players)
        let opened = await workspace.openRecording(recording, at: MediaTimeFragment(seconds: 4), placement: .newTab, takesFocus: true)
        XCTAssertEqual(workspace.selection, recording)
        let tabID = try XCTUnwrap(opened.tabID)
        XCTAssertTrue(opened.playback.map(workspace.document(for: tabID).recordingPlayers.isKept) == true)
        try await assertMoves(opened.playback, to: 4)
    }

    /// Bookmarks, `graphite://` links and new windows open a file at a fragment.
    func testARecordingOpenedAtAFragmentIsAtThatTime() async throws {
        let workspace = try await openedWorkspace(files: ["Note.md": ""])
        let recording = try VaultPath("Talk.wav")
        let openedTab = await workspace.open(recording, atFragment: "t=0:07")
        let tabID = try XCTUnwrap(openedTab)
        let location = try recording.url(in: try XCTUnwrap(workspace.folderAccess?.root))
        try await assertMoves(workspace.document(for: tabID).recordingPlayers.existingPlayback(for: location), to: 7)
        XCTAssertNil(workspace.document(for: tabID).headingScrollRequest, "A time is not a heading.")
        let openedWithoutTime = await workspace.open(recording, atFragment: "Chapter")
        XCTAssertNotNil(openedWithoutTime)
    }
}
