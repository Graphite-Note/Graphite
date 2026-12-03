/**
 * File: PhoneBackLeavesDocumentTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A phone's Back from a tab's first file to the file list closes the file (HUNT-401): the next file opened
 *              starts a history of its own, a launch shows the list, and a file shown again before it closed stays.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Reported on #220 (2026-12-02): on an iPhone a picture opened once came back at every launch, and Back from the note
/// opened after it went to the picture, then to the file list at the picture's folder.
@MainActor
final class PhoneBackLeavesDocumentTests: XCTestCase {
    private var temporaryDirectories: [URL] = []
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeVault() throws -> URL {
        let vault = try TemporaryVault.make(prefix: "PhoneBackVault", for: self).root
        temporaryDirectories.append(vault)
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("assets"), withIntermediateDirectories: true)
        try Data("Shown first, then left for the file list.".utf8).write(to: vault.appendingPathComponent("assets/Diagram notes.md"))
        try Data("A small demo vault.".utf8).write(to: vault.appendingPathComponent("Welcome.md"))
        return vault.resolvingSymlinksInPath()
    }

    func testBackToTheFileListClosesTheFileSoTheNextOneStartsItsOwnHistory() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        let leftFile = try VaultPath("assets/Diagram notes.md")
        await workspace.open(leftFile)

        workspace.leaveDocumentForFileList()
        await workspace.closeDocumentLeftForFileList()

        XCTAssertNil(workspace.selection, "Nothing is open behind the list.")
        XCTAssertEqual(workspace.openTabCount, 1)
        XCTAssertEqual(workspace.layout.closedPaths, [leftFile], "Reopen Closed Tab brings the file back.")
        await workspace.open(try VaultPath("Welcome.md"))
        XCTAssertEqual(workspace.history.entries.map(\.name), ["Welcome.md"], "Back from Welcome goes to the list, not to the file left.")
        XCTAssertEqual(PhoneBackTarget(history: workspace.history), .fileList)
    }

    func testANoteOpenedWithTheListInFrontGoesBackToTheListAndALinkFromItBackToIt() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        let welcome = try VaultPath("Welcome.md")
        await workspace.open(welcome)
        // The list in front again without leaving Welcome (a tag's search), then a note chosen there.
        await workspace.open(try VaultPath("assets/Diagram notes.md"))
        workspace.markHistoryOpenedFromFileList()
        XCTAssertEqual(PhoneBackTarget(history: workspace.history), .fileList, "Back goes where the note was opened from.")
        XCTAssertTrue(workspace.history.canGoBack, "The palette's Go Back still reaches Welcome.")
        await workspace.open(welcome)
        XCTAssertEqual(PhoneBackTarget(history: workspace.history), .previousNote(try VaultPath("assets/Diagram notes.md")),
                       "Welcome, opened from that note, goes back to it.")
    }

    func testTheEmptyTabTakesTheClosedFilesPlaceInFrontAndTheOtherTabsStay() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        await workspace.open(try VaultPath("Welcome.md"))
        let welcomeTab = workspace.layout.activeTab.id
        await workspace.open(try VaultPath("assets/Diagram notes.md"), placement: .newTab)
        let leftTab = workspace.layout.activeTab.id

        workspace.leaveDocumentForFileList()
        await workspace.closeDocumentLeftForFileList()

        let tabs = workspace.layout.focusedGroup.tabs
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(tabs.first?.id, welcomeTab, "The other tab stays where it was.")
        XCTAssertFalse(tabs.contains { tab in tab.id == leftTab })
        XCTAssertEqual(workspace.layout.activeTab.id, tabs.last?.id, "The empty tab is in front, where the file was.")
        XCTAssertNil(workspace.selection, "The list stays in front, not the tab beside it.")
    }

    func testAFileOpenedBeforeTheListIsInFrontStillReplacesTheFileLeft() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        await workspace.open(try VaultPath("assets/Diagram notes.md"))

        workspace.leaveDocumentForFileList()
        await workspace.open(try VaultPath("Welcome.md"))

        XCTAssertEqual(workspace.history.entries.map(\.name), ["Welcome.md"])
        XCTAssertNil(workspace.tabLeftForFileList)
    }

    func testAFileShownAgainBeforeItClosedStaysOpenWithItsHistory() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        await workspace.open(try VaultPath("Welcome.md"))
        await workspace.open(try VaultPath("assets/Diagram notes.md"))
        await workspace.moveInHistory(steps: -1)

        workspace.leaveDocumentForFileList()
        workspace.keepDocumentLeftForFileList()
        await workspace.closeDocumentLeftForFileList()

        XCTAssertEqual(workspace.selection?.name, "Welcome.md")
        XCTAssertEqual(workspace.history.entries.map(\.name), ["Welcome.md", "Diagram notes.md"])
    }

    func testALaunchAfterBackToTheFileListOpensNothing() async throws {
        let vault = try makeVault()
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("assets/Diagram notes.md"))
        workspace.leaveDocumentForFileList()
        await workspace.closeDocumentLeftForFileList()

        let relaunched = device.makeWorkspace()
        await relaunched.restoreVault()

        XCTAssertNotNil(relaunched.store)
        XCTAssertNil(relaunched.selection, "The list comes to the front, not the file left (it was a picture on #220).")
    }
}
