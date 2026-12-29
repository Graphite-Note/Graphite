/**
 * File: MenuBarPaletteItemsTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Commands that were only in the command palette have menu bar items (Focus Mode, Show Bookmarks, Show
 *              Calendar, Fold All, Unfold All, Close Other Tabs, Pin Tab, Move Tab to Other Side), each acting on the
 *              window as the palette's does, and the Insert menu keeps its items, dimmed, while no note is edited.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MenuBarPaletteItemsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    func testTheCommandsAreMenuBarItemsWithTheirMenuTitlesAndCloseOtherTabsTakesSafarisShortcut() {
        let commands: [GraphiteCommand] = [.toggleFocusMode, .showBookmarks, .showCalendar, .foldAll, .unfoldAll, .closeOtherTabs, .togglePin,
                                           .moveTabToOtherSide]
        for command in commands {
            guard case .menuBar = command.binding else { return XCTFail("\(command) is a menu bar item.") }
            XCTAssertFalse(command.macMenuTitles.isEmpty, "\(command)")
        }
        XCTAssertEqual(GraphiteCommand.closeOtherTabs.defaults.defaultCombinations, [KeyCombination([.command, .option], .character("W"))])
        #if os(macOS)
        XCTAssertTrue(GraphiteCommand.useSelectionForFind.isAvailable(on: .macOS))
        XCTAssertFalse(GraphiteCommand.useSelectionForFind.isAvailable(on: .iPadOS))
        XCTAssertTrue(GraphiteCommand.useSelectionForFind.defaults.defaultCombinations.isEmpty, "⌘E toggles the reading view.")
        #endif
    }

    func testTheTabItemsActOnTheTabInFrontAndCloseOtherTabsWaitsForASecondTab() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["One.md": "One.", "Two.md": "Two."])
        _ = try await testBed.open("One.md", in: workspace)
        XCTAssertNil(workspace.tabMenuActions().closeOtherTabs, "One tab has no others.")
        XCTAssertNil(workspace.tabMenuActions().reopenClosedTab, "No tab was closed.")

        _ = await workspace.open(try VaultPath("Two.md"), placement: .newTab)
        let actions = workspace.tabMenuActions()
        XCTAssertFalse(actions.isPinned)
        actions.togglePin?()
        XCTAssertTrue(workspace.layout.activeTab.isPinned)
        XCTAssertTrue(workspace.tabMenuActions().isPinned)
        workspace.tabMenuActions().togglePin?()

        let shownPath = workspace.layout.activeTab.path
        try XCTUnwrap(workspace.tabMenuActions().moveToOtherSide)()
        XCTAssertTrue(workspace.layout.isSplit)
        XCTAssertEqual(workspace.layout.activeTab.path, shownPath, "The tab moved keeps its note.")

        try XCTUnwrap(workspace.tabMenuActions().closeTab)()
        let deadline = Date().addingTimeInterval(5)
        while !workspace.layout.canReopenClosedTab, Date() < deadline { await Task.yield() }
        XCTAssertNotNil(workspace.tabMenuActions().reopenClosedTab)
    }

    /// Beside pinned tabs only, the item closed nothing.
    func testCloseOtherTabsIsOfferedOnlyWhenATabThatIsNotPinnedWouldClose() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["One.md": "One.", "Two.md": "Two."])
        _ = try await testBed.open("One.md", in: workspace)
        workspace.tabMenuActions().togglePin?()
        _ = await workspace.open(try VaultPath("Two.md"), placement: .newTab)
        XCTAssertEqual(workspace.layout.focusedGroup.tabs.count, 2)

        XCTAssertNil(workspace.tabMenuActions().closeOtherTabs)
        XCTAssertFalse(offersCloseOtherTabsInThePalette(workspace))

        workspace.togglePin(try XCTUnwrap(workspace.layout.focusedGroup.tabs.first).id)
        XCTAssertNotNil(workspace.tabMenuActions().closeOtherTabs)
        XCTAssertTrue(offersCloseOtherTabsInThePalette(workspace))
    }

    private func offersCloseOtherTabsInThePalette(_ workspace: WorkspaceModel) -> Bool {
        let window = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {},
                                   showSidebar: {}, showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {},
                                   toggleFocusMode: {}, isFocusModeActive: false)
        return WorkspaceCommandList.commands(for: workspace, window: window).contains { command in command.id == "close-other-tabs" }
    }

    func testTheViewItemsShowThePanelsAndFoldTheNoteInFront() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "# One\nbody\n# Two\nbody\n"])
        XCTAssertNil(workspace.viewMenuPanelActions(window: nil).foldAll, "No note, nothing to fold.")
        _ = try await testBed.open("Note.md", in: workspace)
        workspace.preferences.setEnabled(.bookmarks, true)
        var shownSidebar = 0
        let window = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {},
                                   showSidebar: { shownSidebar += 1 }, showLinksInspector: {}, create: { _ in }, showTemplatePicker: {},
                                   showTabOverview: {}, toggleFocusMode: {}, isFocusModeActive: true)
        let actions = workspace.viewMenuPanelActions(window: window)
        XCTAssertTrue(actions.isFocusModeActive)
        XCTAssertNotNil(actions.toggleFocusMode)
        workspace.sidebarSearch.query = "words"
        try XCTUnwrap(actions.showBookmarks)()
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .bookmarks)
        XCTAssertEqual(workspace.sidebarSearch.query, "", "The panel shows in place of the search's results.")
        XCTAssertEqual(shownSidebar, 1)

        XCTAssertNil(actions.unfoldAll, "Nothing is folded yet.")
        try XCTUnwrap(actions.foldAll)()
        let note = try XCTUnwrap(workspace.markdownSession)
        XCTAssertFalse(note.foldedKeys.isEmpty)
        try XCTUnwrap(workspace.viewMenuPanelActions(window: window).unfoldAll)()
        XCTAssertTrue(note.foldedKeys.isEmpty)
    }

    func testTheCommandsThatWereOnlyInThePaletteHaveMenuItems() {
        let commands: [GraphiteCommand] = [.openVault, .revealFile, .collapseFolders, .browseSnapshots, .openLocalHistory, .reviewOtherVersions,
                                           .openLocalMap]
        for command in commands {
            guard case .menuBar = command.binding else { return XCTFail("\(command) is a menu bar item.") }
            XCTAssertFalse(command.macMenuTitles.isEmpty, "\(command)")
        }
    }

    func testRevealInSidebarWaitsForAFileAndCollapseAllFoldersForAnOpenFolder() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Course/Week 1/Note.md": "Text."])
        XCTAssertNil(workspace.viewMenuPanelActions(window: nil).revealInSidebar, "No file is open.")
        XCTAssertNil(workspace.viewMenuPanelActions(window: nil).collapseAllFolders, "No folder is open.")
        _ = try await testBed.open("Course/Week 1/Note.md", in: workspace)

        try XCTUnwrap(workspace.viewMenuPanelActions(window: nil).revealInSidebar)()
        XCTAssertEqual(workspace.expandedFolders, [try VaultPath("Course"), try VaultPath("Course/Week 1")])
        try XCTUnwrap(workspace.viewMenuPanelActions(window: nil).collapseAllFolders)()
        XCTAssertTrue(workspace.expandedFolders.isEmpty)
    }

    func testTheFileMenusVersionItemsShowTheNotesSnapshotsEverySnapshotAndTheVersionsToChooseFrom() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text."])
        workspace.preferences.setEnabled(.fileRecovery, true)
        XCTAssertNil(workspace.fileVersionsMenuActions().showFileRecovery, "No note is in front.")
        try XCTUnwrap(workspace.fileVersionsMenuActions().showAllSnapshots)()
        XCTAssertNotNil(workspace.fileRecoveryRequest)
        XCTAssertNil(workspace.fileRecoveryRequest?.path)

        let note = try VaultPath("Note.md")
        _ = try await testBed.open("Note.md", in: workspace)
        try XCTUnwrap(workspace.fileVersionsMenuActions().showFileRecovery)()
        XCTAssertEqual(workspace.fileRecoveryRequest?.path, note)
        XCTAssertNil(workspace.fileVersionsMenuActions().reviewVersions, "The note has one version.")
        workspace.conflictVersions.conflictedPaths = [note]
        try XCTUnwrap(workspace.fileVersionsMenuActions().reviewVersions)()
        XCTAssertEqual(workspace.conflictVersions.request?.path, note)

        workspace.preferences.setEnabled(.fileRecovery, false)
        XCTAssertNil(workspace.fileVersionsMenuActions().showFileRecovery)
        XCTAssertNil(workspace.fileVersionsMenuActions().showAllSnapshots)
    }

    func testWithoutANoteTheFormatAndInsertMenusKeepTheirItems() {
        let entries = EditorMenuEntries.withoutANote
        XCTAssertFalse(entries.insert.isEmpty)
        XCTAssertFalse(entries.format.isEmpty)
        XCTAssertFalse(entries.insert.map(\.title).contains("Available While Editing a Note"))
    }

    func testWithoutANoteTheFormatMenuKeepsItsColorMenuWhileTheColorsFeatureIsOn() {
        let palette = GraphitePreferences.colorPalette(decoding: nil)
        let formatTitles = EditorMenuEntries.withoutANote(colors: palette).format.flatMap { entry -> [String] in
            if case .group(let groupEntries) = entry.content { return groupEntries.map(\.title) }
            return [entry.title]
        }
        XCTAssertTrue(formatTitles.contains("Color"), "The menu bar's Format menu lists Color, dimmed, with no note in front.")
        XCTAssertTrue(formatTitles.contains("Paragraph"))
        let withoutColors = EditorMenuEntries.withoutANote(colors: nil).format.flatMap { entry -> [String] in
            if case .group(let groupEntries) = entry.content { return groupEntries.map(\.title) }
            return [entry.title]
        }
        XCTAssertFalse(withoutColors.contains("Color"), "While the Colors feature is off there is no Color menu.")
    }
}
