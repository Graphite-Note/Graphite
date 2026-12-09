/**
 * File: PhoneBackLeavesDocumentTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The phone's Home closes the file it leaves for the file list (HUNT-401) and shows the vault's root: the
 *              empty tab in its place goes on with its history, a launch shows the list, and a file shown again before
 *              it closed stays.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 09/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Reported on #220 (2026-12-02): on an iPhone a picture opened once came back at every launch. Since 2026-12-04 Back goes
/// to the previous note wherever the note in front came from, so the note opened after the picture goes back to it.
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
        try Data("Opened from the list after Home.".utf8).write(to: vault.appendingPathComponent("Later.md"))
        return vault.resolvingSymlinksInPath()
    }

    func testHomeClosesTheFileAndTheNextFileOpenedGoesOnWithItsHistory() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        let leftFile = try VaultPath("assets/Diagram notes.md")
        await workspace.open(leftFile)

        workspace.showVaultRootForPhoneHome()
        await workspace.closeDocumentLeftForFileList()

        XCTAssertNil(workspace.selection, "Nothing is open behind the list.")
        XCTAssertEqual(workspace.openTabCount, 1)
        XCTAssertEqual(workspace.layout.closedPaths, [leftFile], "Reopen Closed Tab brings the file back.")
        XCTAssertEqual(workspace.history.entries, [leftFile], "The empty tab goes on with the closed tab's history.")
        await workspace.open(try VaultPath("Welcome.md"))
        XCTAssertEqual(workspace.history.entries.map(\.name), ["Diagram notes.md", "Welcome.md"])
        XCTAssertEqual(PhoneBackTarget(history: workspace.history)?.previousNote, leftFile, "Back from Welcome goes to the file left.")
    }

    func testBackGoesToThePreviousNoteAcrossANoteOpenedFromTheListAfterHome() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        let welcome = try VaultPath("Welcome.md")
        let diagramNotes = try VaultPath("assets/Diagram notes.md")
        await workspace.open(welcome)
        await workspace.open(diagramNotes)
        workspace.showVaultRootForPhoneHome()
        await workspace.closeDocumentLeftForFileList()
        await workspace.open(try VaultPath("Later.md"))

        await workspace.moveInHistory(steps: -1)
        XCTAssertEqual(workspace.selection, diagramNotes, "Back from the note opened from the list goes to the note before Home.")
        await workspace.moveInHistory(steps: -1)
        XCTAssertEqual(workspace.selection, welcome)
        XCTAssertNil(PhoneBackTarget(history: workspace.history), "The tab's first note has no Back.")
        XCTAssertEqual(workspace.history.forwardEntries(limit: 5).map(\.path.name), ["Diagram notes.md", "Later.md"])
    }

    /// Asked 2026-12-07: after Home the list showed the note left inside its folders. Opening a note opens none of its
    /// folders and the list shows its place only when asked (Home's Show in File List). Asked 2026-12-09 (#220): Home
    /// leaves the folders as they were, so the folder a note was opened from is still open.
    func testHomeLeavesTheFoldersAsTheyWereAndTheListShowsTheNoteOnlyWhenAsked() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault()
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course/Week 1"), withIntermediateDirectories: true)
        try Data("Inside two folders.".utf8).write(to: vault.appendingPathComponent("Course/Week 1/Lecture.md"))
        try await workspace.openFolderAsVault(vault)
        let lecture = try VaultPath("Course/Week 1/Lecture.md")
        let assets = try VaultPath("assets")
        await workspace.open(lecture)
        workspace.expandedFolders = [assets]

        XCTAssertNil(workspace.openNoteShownInFileTree(), "Its folders are closed: the list does not scroll to it")
        XCTAssertEqual(workspace.expandedFolders, [assets], "and does not open them for it.")
        workspace.revealCurrentFile()
        XCTAssertEqual(workspace.openNoteShownInFileTree(), lecture, "Show in File List opens the way down to it.")
        XCTAssertEqual(workspace.fileRevealRequest?.path, lecture)

        let foldersBeforeHome = workspace.expandedFolders
        workspace.showVaultRootForPhoneHome()
        XCTAssertEqual(workspace.expandedFolders, foldersBeforeHome, "Home opens and closes no folder.")
    }

    func testHomeShowsTheFilesTabWithNoSearchAndNoPluginView() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        await workspace.open(try VaultPath("Welcome.md"))
        workspace.deviceDefaults.set(SidebarPanel.tags.rawValue, forKey: SidebarPanelSettingKey.panel)
        workspace.searchQuery = "diagram"
        workspace.communityPlugins.shownSidebarViewIdentifier = "some-plugin-view"
        let requestBefore = workspace.fileListHomeRequest

        workspace.showVaultRootForPhoneHome()

        XCTAssertEqual(workspace.deviceDefaults.string(forKey: SidebarPanelSettingKey.panel), SidebarPanel.files.rawValue, "The Files tab.")
        XCTAssertEqual(workspace.searchQuery, "")
        XCTAssertNil(workspace.communityPlugins.shownSidebarViewIdentifier)
        XCTAssertEqual(workspace.fileListHomeRequest, requestBefore + 1, "The list is asked to scroll to its top.")
        XCTAssertEqual(workspace.tabLeftForFileList, workspace.layout.activeTab.id, "The note closes once the list is in front.")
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

    func testAFileOpenedBeforeTheListIsInFrontStillReplacesTheFileLeftAndComesAfterIt() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault())
        await workspace.open(try VaultPath("assets/Diagram notes.md"))

        workspace.leaveDocumentForFileList()
        await workspace.open(try VaultPath("Welcome.md"))

        XCTAssertEqual(workspace.openTabCount, 1)
        XCTAssertEqual(workspace.history.entries.map(\.name), ["Diagram notes.md", "Welcome.md"])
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

    func testALaunchAfterHomeOpensNothing() async throws {
        let vault = try makeVault()
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Welcome.md"))
        await workspace.open(try VaultPath("assets/Diagram notes.md"))
        workspace.showVaultRootForPhoneHome()
        await workspace.closeDocumentLeftForFileList()

        let relaunched = device.makeWorkspace()
        await relaunched.restoreVault()

        XCTAssertNotNil(relaunched.store)
        XCTAssertNil(relaunched.selection, "The list comes to the front, not the file left (it was a picture on #220).")
        XCTAssertNil(relaunched.layout.allTabs.first { tab in tab.path != nil }, "Nor any file of the history the empty tab went on with.")
    }
}
