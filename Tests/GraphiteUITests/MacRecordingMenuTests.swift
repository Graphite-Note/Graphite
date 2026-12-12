/**
 * File: MacRecordingMenuTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: On the Mac a recording starts from Tools › Record Audio and Record Video, offered while the Audio Recorder
 *              core plugin is on, and the toolbar's recording control waits for a recording to follow.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

#if os(macOS)
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-12: Record Lecture stood on every note's toolbar, one more item in a full bar for something most notes
/// never use (Docs/Mac-UX-todo.md section 13).
@MainActor
final class MacRecordingMenuTests: XCTestCase {
    func testToolsOffersRecordingWhileTheAudioRecorderIsOn() async throws {
        let vault = try TemporaryVault.make(prefix: "MacRecordingMenu", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)

        workspace.preferences.setEnabled(.audioRecorder, true)
        let actions = try XCTUnwrap(workspace.recordingMenuActions, "Tools offers Record Audio and Record Video.")
        XCTAssertTrue(actions.canStart, "Nothing records yet.")
        XCTAssertFalse(actions.canStop)

        workspace.preferences.setEnabled(.audioRecorder, false)
        XCTAssertNil(workspace.recordingMenuActions, "No recording items while the core plugin is off.")
    }
}
#endif
