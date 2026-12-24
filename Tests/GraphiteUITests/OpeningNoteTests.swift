/**
 * File: OpeningNoteTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The note a phone opens a vault on when no file was left open: the opening note, or the note opened last, never
 *              one that is gone, and nothing in place of a file that was left open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class OpeningNoteTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private static let files = ["Home.md": "Start here.", "Lecture.md": "Notes.", "Earlier.md": "Older notes.", "Picture.png": "A picture."]

    private static let newNotesBesideTheCurrentFile = #"{"newFileLocation":"current"}"#

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// Opens the vault, looks at Earlier, Lecture and the picture in this order, and leaves nothing open.
    private func workspaceLeftOnItsFileList() async throws -> (workspace: WorkspaceModel, vault: URL) {
        let (workspace, vault) = try await testBed.openedWorkspace(files: Self.files)
        for path in ["Earlier.md", "Lecture.md", "Picture.png"] { workspace.recentFiles.record(try VaultPath(path)) }
        XCTAssertNil(workspace.layout.activeTab.path)
        workspace.landsOnNote = true
        return (workspace, vault)
    }

    // MARK: Which note

    func testWithoutAnOpeningNoteTheNoteOpenedLastShowsAndNeverThePictureOpenedAfterIt() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        XCTAssertEqual(workspace.landingNote?.rawValue, "Lecture.md")
        workspace.restoreTabLayout()
        XCTAssertEqual(workspace.layout.activeTab.path?.rawValue, "Lecture.md")
        XCTAssertEqual(workspace.layout.allTabs.count, 1, "In the empty tab, not beside it.")
    }

    func testTheOpeningNoteWinsOverTheNoteOpenedLast() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        workspace.restoreTabLayout()
        XCTAssertEqual(workspace.layout.activeTab.path?.rawValue, "Home.md")
    }

    func testANoteThatIsGoneIsPassedOverWithoutAnError() async throws {
        let (workspace, vault) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Home.md"))
        XCTAssertEqual(workspace.landingNote?.rawValue, "Lecture.md", "The opening note is gone: the last note shows.")
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Lecture.md"))
        XCTAssertEqual(workspace.landingNote?.rawValue, "Earlier.md", "And that one too: the one before it.")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.openingNote?.rawValue, "Home.md", "The choice stays, for a file that comes back.")
    }

    func testAVaultWithNoNoteOpenedAndNoFirstPageShowsItsFileList() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Notes.", "Course/Home.md": "A course's.", "Home.png": "A picture."])
        workspace.landsOnNote = true
        XCTAssertNil(workspace.landingNote)
        workspace.restoreTabLayout()
        XCTAssertNil(workspace.layout.activeTab.path)
    }

    func testAVaultWithNoNoteOpenedOpensOnItsFirstPage() async throws {
        for (files, expected) in [(["README.md", "Index.md", "Home.md"], "Home.md"), (["readme.md", "index.md"], "index.md"), (["Readme.md"], "Readme.md")] {
            let (workspace, _) = try await testBed.openedWorkspace(files: Dictionary(uniqueKeysWithValues: (files + ["Lecture.md"]).map { name in (name, "Text.") }))
            workspace.landsOnNote = true
            XCTAssertEqual(workspace.landingNote?.rawValue, expected, "Named as on the disk.")
            workspace.recentFiles.record(try VaultPath("Lecture.md"))
            XCTAssertEqual(workspace.landingNote?.rawValue, "Lecture.md", "Once a note was opened, the last one shows.")
        }
    }

    func testAFolderNamedAsAFirstPageIsNone() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Home.md/Lecture.md": "Notes."])
        XCTAssertNil(workspace.landingNote)
    }

    /// The library is chosen in Settings as the way into the vault, so only a note chosen there too comes before it.
    func testTheLibraryShowsRatherThanTheLastNoteButNotRatherThanTheOpeningNote() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.preferences.library.presentation = .library
        XCTAssertNil(workspace.landingNote)
        workspace.openingNote = try VaultPath("Home.md")
        XCTAssertEqual(workspace.landingNote?.rawValue, "Home.md")
    }

    // MARK: When

    func testAFileLeftOpenComesBackRatherThanTheOpeningNote() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        try await testBed.open("Earlier.md", in: workspace)
        workspace.saveTabLayout()
        workspace.restoreTabLayout()
        XCTAssertEqual(workspace.layout.activeTab.path?.rawValue, "Earlier.md")
    }

    func testClosingTheLastTabLeavesTheListAndDoesNotOpenTheNoteAgain() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        let tabID = try await testBed.open("Lecture.md", in: workspace)
        await workspace.closeTab(tabID)
        XCTAssertNil(workspace.layout.activeTab.path)
        XCTAssertNil(workspace.selection)
    }

    /// The iPad and the Mac have the file list beside an empty tab, which stays empty.
    func testNothingLandsWhereTheListIsBesideTheTab() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        workspace.landsOnNote = false
        workspace.restoreTabLayout()
        XCTAssertNil(workspace.layout.activeTab.path)
    }

    /// Its folder moved while the list was in front: the window shows what it showed.
    func testAVaultReopenedInItsWindowKeepsItsEmptyTab() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.restoreTabLayout(workspace.layout.saved, isVaultReopened: true)
        XCTAssertNil(workspace.layout.activeTab.path)
    }

    func testTheOpeningNoteOpenInATabBehindTheEmptyOneComesToTheFront() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        var layout = TabLayout()
        layout.show(try VaultPath("Home.md"), inTab: layout.activeTab.id, recordsHistory: true)
        let homeTabID = layout.activeTab.id
        layout.addTab(inGroup: layout.focusedGroup.id)
        let shown = workspace.showingLandingNote(in: layout)
        XCTAssertEqual(shown.activeTab.id, homeTabID, "A file is open in one tab of a side at most.")
        XCTAssertEqual(shown.allTabs.map(\.id), [homeTabID], "The empty tab, with nothing to go back to, is gone.")
        XCTAssertTrue(shown.closedPaths.isEmpty)
    }

    func testAnEmptyTabWithAHistoryStaysBehindTheOpeningNote() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        workspace.openingNote = try VaultPath("Home.md")
        var layout = TabLayout()
        layout.show(try VaultPath("Home.md"), inTab: layout.activeTab.id, recordsHistory: true)
        var history = NavigationHistory()
        history.visit(try VaultPath("Lecture.md"))
        layout.addTab(inGroup: layout.focusedGroup.id, continuedHistory: history)
        let shown = workspace.showingLandingNote(in: layout)
        XCTAssertEqual(shown.activeTab.path?.rawValue, "Home.md")
        XCTAssertEqual(shown.allTabs.count, 2)
    }

    // MARK: No current file

    /// Links that launch Graphite are followed once the vault's tabs are back, with the landing note in front.
    func testALinkThatLaunchedGraphiteMakesItsNoteWhereItDidWithOnlyTheListOpen() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [".obsidian/app.json": Self.newNotesBesideTheCurrentFile, "Course/Lecture.md": "Notes."])
        workspace.recentFiles.record(try VaultPath("Course/Lecture.md"))
        workspace.landsOnNote = true
        workspace.restoreTabLayout()
        XCTAssertEqual(workspace.selection?.rawValue, "Course/Lecture.md")
        XCTAssertEqual(workspace.newFileDirectory(nil).rawValue, "Course", "New Note tapped under the note goes beside it.")
        XCTAssertEqual(workspace.directoryForFilesAskedForFromOutside, .root)

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://new?name=Idea&content=One&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Idea.md", in: vault), "One")
    }

    func testANoteThePersonOpenedIsTheCurrentFileForALink() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [".obsidian/app.json": Self.newNotesBesideTheCurrentFile,
                                                                        "Course/Lecture.md": "Notes.", "Other.md": "Text."])
        workspace.recentFiles.record(try VaultPath("Course/Lecture.md"))
        workspace.landsOnNote = true
        workspace.restoreTabLayout()
        try await testBed.open("Other.md", in: workspace)
        try await testBed.open("Course/Lecture.md", in: workspace)
        XCTAssertEqual(workspace.directoryForFilesAskedForFromOutside.rawValue, "Course")
    }

    // MARK: Keeping the choice

    func testTheOpeningNoteFollowsARenameOfTheNoteAndOfAFolderAboveIt() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Journal/Home.md": "Start here."])
        workspace.openingNote = try VaultPath("Journal/Home.md")
        workspace.followMoveInNavigation(from: try VaultPath("Journal/Home.md"), to: try VaultPath("Journal/Start.md"))
        XCTAssertEqual(workspace.openingNote?.rawValue, "Journal/Start.md")
        workspace.followMoveInNavigation(from: try VaultPath("Journal"), to: try VaultPath("Diary"))
        XCTAssertEqual(workspace.openingNote?.rawValue, "Diary/Start.md")
        workspace.followMoveInNavigation(from: try VaultPath("Other.md"), to: try VaultPath("Elsewhere.md"))
        XCTAssertEqual(workspace.openingNote?.rawValue, "Diary/Start.md", "Another file's move leaves it.")
    }

    func testEachVaultHasItsOwnOpeningNoteKeptOnTheDeviceUntilTheVaultIsForgotten() throws {
        let defaults = try testBed.isolatedDevice().defaults
        let courses = UUID(), recipes = UUID()
        let store = OpeningNoteStore(defaults: defaults)
        store.setOpeningNote(try VaultPath("Courses.md"), forVault: courses)
        store.setOpeningNote(try VaultPath("Menu.md"), forVault: recipes)
        store.forgetVault(recipes)
        let nextLaunch = OpeningNoteStore(defaults: defaults)
        XCTAssertEqual(nextLaunch.openingNote(forVault: courses)?.rawValue, "Courses.md")
        XCTAssertNil(nextLaunch.openingNote(forVault: recipes))
        XCTAssertEqual(OpeningNoteStore.defaultsKey, "GraphiteOpeningNotes")
        nextLaunch.setOpeningNote(nil, forVault: courses)
        XCTAssertNil(OpeningNoteStore(defaults: defaults).openingNote(forVault: courses), "Back to the note opened last.")
    }

    func testTheNotesMenuSetsTheOpeningNoteAndTakesItBack() async throws {
        let (workspace, _) = try await workspaceLeftOnItsFileList()
        let lecture = try VaultPath("Lecture.md")
        workspace.toggleOpeningNote(lecture)
        XCTAssertEqual(workspace.openingNote, lecture)
        workspace.toggleOpeningNote(try VaultPath("Home.md"))
        XCTAssertEqual(workspace.openingNote?.rawValue, "Home.md", "Another note takes its place.")
        workspace.toggleOpeningNote(try VaultPath("Home.md"))
        XCTAssertNil(workspace.openingNote)
    }

    // MARK: Settings

    func testSettingsNamesTheOpeningNoteAndSaysWhenItIsGone() async throws {
        let (workspace, vault) = try await workspaceLeftOnItsFileList()
        XCTAssertEqual(workspace.openingNoteSetting?.valueText, "Last Opened Note")
        workspace.openingNoteSetting?.choose(try VaultPath("Home.md"))
        XCTAssertEqual(workspace.openingNoteSetting?.valueText, "Home")
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Home.md"))
        XCTAssertEqual(workspace.openingNoteSetting?.valueText, "Not Found")
        workspace.openingNoteSetting?.choose(nil)
        XCTAssertEqual(workspace.openingNoteSetting?.valueText, "Last Opened Note")
        XCTAssertNil(WorkspaceModel().openingNoteSetting, "No vault is open, and each vault has its own.")
    }
}
