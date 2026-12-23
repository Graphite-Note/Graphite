/**
 * File: NoteLinkPickerNotesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The notes the Link to Note sheet lists: the vault's notes, however many other files come before them, found by name first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteLinkPickerNotesTests: XCTestCase {
    private func openedWorkspace(files: [String: String]) async throws -> WorkspaceModel {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "NoteLinkPicker", files: files, for: self).root
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        return workspace
    }

    private func listed(_ query: String, in workspace: WorkspaceModel) async throws -> [String] {
        try await workspace.noteLinkPicker(for: try VaultPath("Zoology.md"), insert: { _ in }).search(query).map(\.rawValue)
    }

    /// Sixty scans whose names come first used to fill the sheet's only page, which then said the vault has no notes.
    func testAVaultFullOfOtherFilesStillListsItsNotes() async throws {
        var files = ["Zoology.md": "animals", "Lectures/Week 1.md": "lecture"]
        for number in 0..<60 { files[String(format: "2026 scan %02d.pdf", number)] = "%PDF lecture" }
        let workspace = try await openedWorkspace(files: files)

        let everyNote = try await listed("", in: workspace)
        XCTAssertEqual(everyNote, ["Lectures/Week 1.md", "Zoology.md"])

        workspace.recentFiles.record(try VaultPath("Zoology.md"))
        workspace.recentFiles.record(try VaultPath("2026 scan 01.pdf"))
        let withRecentNotes = try await listed("  ", in: workspace)
        XCTAssertEqual(Set(withRecentNotes), ["Lectures/Week 1.md", "Zoology.md"], "Each note once, and no PDF.")
    }

    /// PDFs whose names hold the word fill the first pages of the search; the note that has it in its text comes after them.
    func testANoteWithTheWordInsideIsFoundBehindOtherFilesNamedByIt() async throws {
        var files = ["Zoology.md": "a lecture", "Plants.markdown": "leaves"]
        for number in 0..<120 { files[String(format: "Lecture %03d.pdf", number)] = "%PDF" }
        let workspace = try await openedWorkspace(files: files)

        let byWord = try await listed("lecture", in: workspace)
        XCTAssertEqual(byWord, ["Zoology.md"])
        let everyNote = try await listed("", in: workspace)
        XCTAssertEqual(everyNote, ["Zoology.md", "Plants.markdown"])
    }

    /// A note is found by a few letters of its name as in the quick switcher, also with a sign the search reads as an operator,
    /// before the notes that only hold the words.
    func testANoteIsFoundByItsNameBeforeTheNotesThatHoldTheWords() async throws {
        let workspace = try await openedWorkspace(files: ["Alpha.md": "about week 1", "Week 1.md": "x", "Tag - work.md": "y"])

        let week = try await listed("week 1", in: workspace)
        XCTAssertEqual(week, ["Week 1.md", "Alpha.md"])
        let byLetters = try await listed("wk1", in: workspace)
        XCTAssertEqual(byLetters, ["Week 1.md"])
        let byWordInside = try await listed("about", in: workspace)
        XCTAssertEqual(byWordInside, ["Alpha.md"])
        let withASign = try await listed("Tag - work", in: workspace)
        XCTAssertEqual(withASign.first, "Tag - work.md")
    }
}
