/**
 * File: WindowClosingTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: What a window saves before Close Window closes it, against real temporary folders, and the command's
 *              place in the one list of commands.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Close Window on the iPad saves the window as leaving the screen does before its scene goes, and keeps a window whose
/// edits could not be saved (`WindowClosingHostedTests` closes real windows).
@MainActor
final class WindowClosingTests: XCTestCase {
    private var processServices: ProcessServices!

    override func setUp() async throws {
        processServices = try IsolatedWorkspaceDevice.make(for: self).makeServices()
    }

    func testClosingAWindowSavesWhatItsNoteHolds() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed just before closing"

        let mayClose = await window.saveBeforeClosingWindow()

        XCTAssertTrue(mayClose)
        XCTAssertFalse(note.hasUnsavedChanges)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Lecture.md"), encoding: .utf8), "typed just before closing")
        XCTAssertNil(window.errorMessage)
    }

    /// A folder that refuses the save: the window stays open with the error, and the text is kept in a draft outside the
    /// vault, so closing it later or the app ending loses nothing.
    func testAWindowWhoseNoteCannotBeSavedStaysOpenAndShowsWhy() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let (window, note) = try await window(showing: "Folder/Lecture.md", in: vault)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "typed"

        let mayClose = await window.saveBeforeClosingWindow()

        XCTAssertFalse(mayClose)
        XCTAssertNotNil(window.errorMessage)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed".utf8)])
    }

    /// Obsidian's command and Mac shortcut, on the iPad only: the Mac's File menu closes windows through AppKit with the
    /// same ⇧⌘W, and ⌘W stays Close Tab's.
    func testCloseWindowIsObsidiansCommandWithShiftCommandWOnTheIPadOnly() {
        XCTAssertEqual(GraphiteCommand.closeWindow.identifier, "workspace:close-window")
        XCTAssertEqual(GraphiteCommand.closeWindow.defaults.defaultCombinations, [KeyCombination([.command, .shift], .character("W"))])
        XCTAssertTrue(GraphiteCommand.closeWindow.isAvailable(on: .iPadOS))
        XCTAssertFalse(GraphiteCommand.closeWindow.isAvailable(on: .macOS))
        XCTAssertNil(SystemKeyboardShortcuts(platform: .iPadOS).shortcut(matching: KeyCombination([.command, .shift], .character("W"))))
    }

    private func makeVault(_ files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "CloseWindowVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func window(showing relativePath: String, in vault: URL) async throws -> (WorkspaceModel, MarkdownSession) {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        await window.open(try VaultPath(relativePath))
        return (window, try XCTUnwrap(window.tabDocuments.values.compactMap(\.markdownSession).first))
    }
}
