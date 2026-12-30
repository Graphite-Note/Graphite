/**
 * File: ItemsMovedOnAtOnceTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A file another app renames twice within moments is followed to its last name, with its tab, its text and all
 *              that is kept by its path, and nothing is asked (HUNT-1773).
 *
 * Authors: Bahey Shalash
 * Version: 0.31
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ItemsMovedOnAtOnceTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func move(_ path: String, to newPath: String, in vault: URL) throws {
        try FileManager.default.moveItem(at: vault.appendingPathComponent(path), to: vault.appendingPathComponent(newPath))
    }

    private func path(_ rawPath: String) throws -> VaultPath { try VaultPath(rawPath) }

    /// The window hears of both renames when the file has its last name already.
    func testANoteRenamedTwiceGoesOnUnderItsLastNameWithItsUnsavedText() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        let tabID = try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "typed"
        try move("Lecture.md", to: "Second.md", in: vault)
        try move("Second.md", to: "Third.md", in: vault)

        // As the reports come: the second while the first is looked at.
        let first = Task { await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Second.md")) }
        let second = Task { await workspace.followExternalMove(from: vault.appendingPathComponent("Second.md"), to: vault.appendingPathComponent("Third.md")) }
        await first.value
        await second.value

        XCTAssertTrue(workspace.openMarkdownSession(at: try path("Third.md")) === note)
        XCTAssertEqual(workspace.layout.allTabs.first { tab in tab.id == tabID }?.path, try path("Third.md"))
        XCTAssertEqual(try testBed.text(of: "Third.md", in: vault), "typed")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".md") }.sorted(), ["Other.md", "Third.md"])
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertNil(note.errorMessage)
        XCTAssertNil(workspace.errorMessage)
    }

    /// A save in between finds no file, which is no other version.
    func testANoteSavedBetweenTheRenamesAsksNothing() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try move("Lecture.md", to: "Second.md", in: vault)
        try move("Second.md", to: "Third.md", in: vault)
        note.text = "typed"
        try? await note.save() // Refused: the file is at neither place the window knows.
        await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Second.md"))
        await workspace.followExternalMove(from: vault.appendingPathComponent("Second.md"), to: vault.appendingPathComponent("Third.md"))

        XCTAssertEqual(note.path, try path("Third.md"))
        XCTAssertEqual(try testBed.text(of: "Third.md", in: vault), "typed")
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertNil(note.errorMessage)
        XCTAssertNil(workspace.errorMessage)
    }

    func testTheFolderANoteWasRenamedInGoesOnToItsLastName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Week/A.md": "a", "Week/B.md": "b"])
        try await testBed.open("Week/A.md", in: workspace)
        let first = try XCTUnwrap(workspace.markdownSession)
        try await testBed.open("Week/B.md", in: workspace, placement: .newTab)
        let second = try XCTUnwrap(workspace.markdownSession)
        let moves = [("Week", "Course"), ("Course/A.md", "Course/Intro.md"), ("Course", "Archive")]
        for (oldPath, newPath) in moves { try move(oldPath, to: newPath, in: vault) }
        for (oldPath, newPath) in moves {
            await workspace.followExternalMove(from: vault.appendingPathComponent(oldPath), to: vault.appendingPathComponent(newPath))
        }

        XCTAssertEqual(first.path, try path("Archive/Intro.md"))
        XCTAssertEqual(second.path, try path("Archive/B.md"))
        XCTAssertNil(workspace.errorMessage)
    }

    /// Another window renames the folder and deletes it at once. macOS can report the rename before or after the deletion is
    /// told: the tab stayed at a name nothing had any more.
    func testAFolderMovedAndDeletedByAnotherWindowLeavesNoTab() async throws {
        for hearsOfTheMoveFirst in [true, false] {
            let (workspace, vault) = try await testBed.openedWorkspace(files: ["Week/A.md": "a", "Other.md": ""])
            try await testBed.open("Other.md", in: workspace)
            try await testBed.open("Week/A.md", in: workspace, placement: .newTab)
            let oldLocation = vault.appendingPathComponent("Week"), newLocation = vault.appendingPathComponent("Course")
            try move("Week", to: "Course", in: vault)
            try FileManager.default.removeItem(at: newLocation)
            if hearsOfTheMoveFirst { await workspace.followExternalMove(from: oldLocation, to: newLocation) }
            workspace.closeTabsOfItemDeletedInAnotherWindow(at: newLocation)
            if !hearsOfTheMoveFirst { await workspace.followExternalMove(from: oldLocation, to: newLocation) }
            XCTAssertEqual(workspace.layout.allTabs.compactMap(\.path), [try path("Other.md")], "Move first: \(hearsOfTheMoveFirst)")
            XCTAssertNil(workspace.errorMessage)
        }
    }

    func testTextNotSavedKeepsItsTabWhenItsNoteWasMovedAndDeletedByAnotherWindow() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "typed"
        try move("Lecture.md", to: "Second.md", in: vault)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Second.md"))
        workspace.closeTabsOfItemDeletedInAnotherWindow(at: vault.appendingPathComponent("Second.md"))
        await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Second.md"))
        XCTAssertTrue(workspace.markdownSession === note)
        XCTAssertEqual(note.text, "typed")
    }

    func testAnItemRenamedAndPutBackStaysWhereItIs() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "saved"])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Second.md"))
        await workspace.followExternalMove(from: vault.appendingPathComponent("Second.md"), to: vault.appendingPathComponent("Lecture.md"))
        XCTAssertEqual(note.path, try path("Lecture.md"))
        XCTAssertNil(workspace.errorMessage)
    }

    /// A name in between used by two items, as an app's name for a file it is still writing: the item that was thrown away
    /// there is not the one that went on, whose tab lost its note to the other's.
    func testANameUsedAgainLeadsOnlyTheItemThatWentOn() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "lecture", "Other.md": "other"])
        let lectureTab = try await testBed.open("Lecture.md", in: workspace)
        let lecture = try XCTUnwrap(workspace.markdownSession)
        let otherTab = try await testBed.open("Other.md", in: workspace, placement: .newTab)
        let other = try XCTUnwrap(workspace.markdownSession)
        lecture.text = "typed"
        try move("Lecture.md", to: "Working.md", in: vault)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Working.md"))
        try move("Other.md", to: "Working.md", in: vault)
        try move("Working.md", to: "Final.md", in: vault)
        for (oldPath, newPath) in [("Lecture.md", "Working.md"), ("Other.md", "Working.md"), ("Working.md", "Final.md")] {
            await workspace.followExternalMove(from: vault.appendingPathComponent(oldPath), to: vault.appendingPathComponent(newPath))
        }

        XCTAssertEqual(lecture.path, try path("Lecture.md"))
        XCTAssertEqual(lecture.text, "typed")
        XCTAssertTrue(workspace.openMarkdownSession(at: try path("Final.md")) === other)
        XCTAssertEqual(workspace.layout.allTabs.map(\.id), [lectureTab, otherTab])
        XCTAssertEqual(try testBed.text(of: "Final.md", in: vault), "other")
        // Nothing was written for the note whose file is gone, though it says so as soon as its text would be saved.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".md") }, ["Final.md"])
    }

    /// Moments, not minutes: by then the name in between can be another file's.
    func testAMoveMuchLaterIsAnotherItems() throws {
        var unfollowed = UnfollowedMoves()
        unfollowed.remember(.init(oldPath: try path("A.md"), newPath: try path("B.md")), at: .zero)
        let move = UnfollowedMoves.Move(oldPath: try path("B.md"), newPath: try path("C.md"))
        var remembered = unfollowed
        XCTAssertEqual(remembered.ways(goingOnWith: move, at: .seconds(1)), [.init(oldPath: try path("A.md"), newPath: try path("C.md")), move])
        XCTAssertEqual(unfollowed.ways(goingOnWith: move, at: .seconds(60)), [move])
    }
}
