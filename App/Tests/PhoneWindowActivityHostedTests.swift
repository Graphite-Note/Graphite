/**
 * File: PhoneWindowActivityHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Import from Another App's sheet and a notice, asked for while a phone shows its file list, are on screen
 *              over the list (HUNT-1231).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Run on the iPhone simulator: an iPad shows its documents beside the file list. The window is the root view of a small
/// vault of made-up notes with nothing open, so the file list is in front; nothing here plays sound.
@MainActor
final class PhoneWindowActivityHostedTests: SettingsHostedTestCase {
    private func windowWithTheFileListInFront() async throws -> (workspace: WorkspaceModel, controller: UIViewController) {
        let vault = try TemporaryVault.make(prefix: "PhoneWindowActivity", files: ["First.md": "# First\n"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace))
        _ = try await element(in: controller, "First in the file list") { object in object.accessibilityLabel?.hasPrefix("First") == true }
        XCTAssertNil(workspace.selection, "Nothing is open, so the file list is in front.")
        return (workspace, controller)
    }

    func testTheImportSheetOpensOverTheFileList() async throws {
        guard isPhone else { return }
        let (workspace, controller) = try await windowWithTheFileListInFront()

        workspace.chooseNoteAppExport(into: nil)

        try await waitUntil("the import sheet over the file list", timeoutSeconds: 10) { controller.presentedViewController?.viewIfLoaded?.window != nil }
        workspace.noteAppImportChoice = nil
        try await waitUntil("the sheet closes", timeoutSeconds: 10) { controller.presentedViewController == nil }
    }

    func testANoticeShowsOverTheFileListAndIsDismissedThere() async throws {
        guard isPhone else { return }
        let (workspace, controller) = try await windowWithTheFileListInFront()

        workspace.notice = "“Old note” was moved to the vault's trash folder."

        let dismiss = try await element(in: controller, "Dismiss on the notice") { object in object.accessibilityLabel == "Dismiss" }
        let window = try XCTUnwrap(controller.view.window)
        XCTAssertTrue(window.bounds.contains(dismiss.accessibilityFrame), "The notice is on screen, not on the column the list hides.")
        await follow(dismiss)
        try await waitUntil("the notice is gone", timeoutSeconds: 10) { workspace.notice == nil }
    }
}
#endif
