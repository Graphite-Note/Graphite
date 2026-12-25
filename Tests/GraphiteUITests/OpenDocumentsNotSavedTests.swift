/**
 * File: OpenDocumentsNotSavedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A rename, a copy or a property's new name given up for a note that cannot be saved says which note that is.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class OpenDocumentsNotSavedTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    /// A change of files names the document in its way: “This file changed outside Graphite” alone read as if the renamed file had.
    func testAnItemThatCannotBeSavedItselfIsNotChanged() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Lecture.md": "One\n", "Other.md": "Text\n"])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan } // A rename is refused before.
        let lecture = try VaultPath("Course/Lecture.md"), course = try VaultPath("Course")
        let note = try await noteNoSaveReaches(lecture, typed: "One, and what was typed\n", in: workspace, vault: vault)

        let actions: [@MainActor @Sendable () async -> Void] = [
            { await workspace.rename(lecture, to: "Seminar") }, { await workspace.duplicate(lecture) }, { await workspace.duplicate([lecture]) },
            { await workspace.rename(course, to: "Archive") }, { await workspace.duplicate(course) }
        ]
        for action in actions {
            workspace.errorMessage = nil
            await action()
            let message = workspace.errorMessage ?? "no message"
            XCTAssertTrue(message.hasPrefix("Nothing was changed, because “Lecture.md” could not be saved first."), message)
        }
        XCTAssertEqual(try items(of: vault), ["Course", "Other.md"])
        XCTAssertEqual(note.text, "One, and what was typed\n")
    }

    /// One note in a tab behind that no save reached held up every rename, move and copy in the vault.
    func testAnotherNoteThatCannotBeSavedHoldsNothingUp() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Lecture.md": "---\nroom: 1\n---\n", "Linking.md": "See [[Lecture]].\n", "Behind.md": "One\n", ".obsidian/app.json": Self.updatesLinks
        ])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        let note = try await noteNoSaveReaches(try VaultPath("Behind.md"), typed: "One, with a link to [[Linking]]\n", in: workspace, vault: vault)

        await workspace.duplicate([try VaultPath("Lecture.md")])
        XCTAssertNil(workspace.errorMessage)
        await workspace.rename(try VaultPath("Lecture.md"), to: "Seminar")
        XCTAssertNil(workspace.errorMessage)
        await workspace.renameProperty("room", to: "place")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try items(of: vault), ["Behind.md", "Lecture 1.md", "Linking.md", "Seminar.md"])
        XCTAssertEqual(try testBed.text(of: "Linking.md", in: vault), "See [[Seminar]].\n")
        XCTAssertEqual(try testBed.text(of: "Seminar.md", in: vault), "---\nplace: 1\n---\n")
        XCTAssertEqual(note.text, "One, with a link to [[Linking]]\n")
        XCTAssertTrue(note.hasExternalConflict, "It still asks about its two versions.")
        XCTAssertEqual(try testBed.text(of: "Behind.md", in: vault), Self.otherVersion)
    }

    /// The links are planned from the files: one only typed would stay on the old name, and nobody would hear of it.
    func testANoteWithALinkOnlyTypedHoldsUpTheMoveAndIsNamed() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Lecture.md": "Text\n", "Behind.md": "One\n", ".obsidian/app.json": Self.updatesLinks
        ])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        _ = try await noteNoSaveReaches(try VaultPath("Behind.md"), typed: "See [[Lecture]]\n", in: workspace, vault: vault)

        await workspace.rename(try VaultPath("Lecture.md"), to: "Seminar")

        let message = workspace.errorMessage ?? "no message"
        XCTAssertTrue(message.hasPrefix("Nothing was changed, because “Behind.md” could not be saved first."), message)
        XCTAssertEqual(try items(of: vault), ["Behind.md", "Lecture.md"])
    }

    /// Its next save would have put the old link back over the one the move wrote, or been refused.
    func testANoteWithALinkInItsFileHoldsUpTheMove() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Lecture.md": "Text\n", "Behind/Notes.md": "See [[Lecture]]\n", ".obsidian/app.json": Self.updatesLinks
        ])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        let folder = vault.appendingPathComponent("Behind")
        let path = try VaultPath("Behind/Notes.md")
        await workspace.open(path)
        let note = try XCTUnwrap(workspace.openMarkdownSession(at: path))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // Only for the clean-up.
        note.text = "The link is gone\n"

        await workspace.rename(try VaultPath("Lecture.md"), to: "Seminar")

        let message = workspace.errorMessage ?? "no message"
        XCTAssertTrue(message.hasPrefix("Nothing was changed, because “Notes.md” could not be saved first."), message)
        XCTAssertEqual(try items(of: vault), ["Behind", "Lecture.md"])
        XCTAssertEqual(try testBed.text(of: "Behind/Notes.md", in: vault), "See [[Lecture]]\n")
    }

    func testANoteWithThePropertyHoldsUpItsRenaming() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "---\nroom: 1\n---\n", "Behind.md": "One\n"])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        _ = try await noteNoSaveReaches(try VaultPath("Behind.md"), typed: "---\nRoom: 2\n---\n", in: workspace, vault: vault)

        await workspace.renameProperty("room", to: "place")

        let message = workspace.errorMessage ?? "no message"
        XCTAssertTrue(message.hasPrefix("Nothing was changed, because “Behind.md” could not be saved first."), message)
        XCTAssertEqual(try testBed.text(of: "Lecture.md", in: vault), "---\nroom: 1\n---\n")
    }

    // MARK: Helpers

    private static let updatesLinks = #"{"alwaysUpdateLinks":true}"#
    private static let otherVersion = "Changed by another app\n"

    /// The note at `path`, open and typed in, after another app changed its file: its saves are refused until the person chooses.
    private func noteNoSaveReaches(_ path: VaultPath, typed: String, in workspace: WorkspaceModel, vault: URL) async throws -> MarkdownSession {
        await workspace.open(path)
        let note = try XCTUnwrap(workspace.openMarkdownSession(at: path))
        note.text = typed
        try Data(Self.otherVersion.utf8).write(to: vault.appendingPathComponent(path.rawValue))
        return note
    }

    private func items(of vault: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in !name.hasPrefix(".") }.sorted()
    }
}
