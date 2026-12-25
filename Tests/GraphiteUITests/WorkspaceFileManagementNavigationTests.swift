/**
 * File: WorkspaceFileManagementNavigationTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: What renaming, moving and deleting files does to the tabs, selection and unlocked PDFs.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import XCTest
import Observation
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceFileManagementNavigationTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// HUNT-183: renaming the open file changed the selection like opening a file does, and a
    /// phone slid the document over the file list the person was working in.
    func testRenamingTheOpenFileIsNotTakenForOpeningAFile() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Old.md": "Old.", "Other.md": "Other."])
        try await waitUntil { workspace.hasCompletedIndexScan }
        try await testBed.open("Old.md", in: workspace)
        XCTAssertFalse(workspace.takeSelectionChangeFromFileManagement(), "Opening a file is not file management.")

        await workspace.rename(try VaultPath("Old.md"), to: "New")

        XCTAssertEqual(workspace.selection?.rawValue, "New.md")
        XCTAssertTrue(workspace.takeSelectionChangeFromFileManagement())
        XCTAssertFalse(workspace.takeSelectionChangeFromFileManagement(), "Asking once answers once.")
    }

    func testDeletingTheOpenFileWhileAnotherTabIsOpenIsNotTakenForOpeningAFile() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["First.md": "First.", "Second.md": "Second."])
        try await testBed.open("First.md", in: workspace)
        try await testBed.open("Second.md", in: workspace, placement: .newTab)
        _ = workspace.takeSelectionChangeFromFileManagement()

        workspace.forgetInNavigation(try VaultPath("Second.md"))

        XCTAssertEqual(workspace.selection?.rawValue, "First.md")
        XCTAssertTrue(workspace.takeSelectionChangeFromFileManagement())
    }

    /// The words typed after the deletion had saved the note went with its tab: they were in no file, draft or trash.
    func testWhatIsTypedWhileItsNoteIsBeingDeletedStaysInItsTab() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [".obsidian/app.json": #"{"trashOption":"local"}"#, "Lecture.md": "Saved."])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        // The offer to undo comes once the file is gone, and before the tab closes.
        withObservationTracking { _ = workspace.fileUndo.offer } onChange: { MainActor.assumeIsolated { note.text += " Typed." } }

        await workspace.delete(try VaultPath("Lecture.md"))

        XCTAssertEqual(try testBed.text(of: ".trash/Lecture.md", in: vault), "Saved.")
        XCTAssertEqual(workspace.layout.allTabs.map(\.path), [try VaultPath("Lecture.md")])
        XCTAssertEqual(workspace.markdownSession?.text, "Saved. Typed.")
        try? await note.save() // Refused: the file is gone.
        XCTAssertTrue(note.hasExternalConflict, "The tab offers to save a copy.")
        await workspace.undoLastFileAction()
        // At once: the watch of the folder reports a file that went and came back only most of the time.
        XCTAssertEqual(try testBed.text(of: "Lecture.md", in: vault), "Saved. Typed.")
        XCTAssertFalse(note.hasExternalConflict)
    }

    /// The setting read was that of the vault open by then, which deleted for good, and that vault's note of the name lost its tab.
    func testAFileDeletedAsAnotherVaultOpensGoesWhereItsOwnVaultSays() async throws {
        let (workspace, university) = try await testBed.openedWorkspace(files: [".obsidian/app.json": #"{"trashOption":"local"}"#, "Lecture.md": "University"])
        let home = try testBed.makeVault(files: [".obsidian/app.json": #"{"trashOption":"none"}"#, "Lecture.md": "Home"])
        let readStarted = expectation(description: "The note is being read for its copy")
        readStarted.assertForOverFulfill = false
        let presenter = PausingNotePresenter(location: university.appendingPathComponent("Lecture.md"), readStarted: readStarted)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { presenter.resumeRead(); NSFileCoordinator.removeFilePresenter(presenter) }

        let deleting = Task { await workspace.delete(try VaultPath("Lecture.md")) }
        await fulfillment(of: [readStarted], timeout: 5)
        try await workspace.openFolderAsVault(home)
        try await testBed.open("Lecture.md", in: workspace)
        presenter.resumeRead()
        try await deleting.value

        XCTAssertEqual(try testBed.text(of: ".trash/Lecture.md", in: university), "University")
        XCTAssertEqual(workspace.markdownSession?.text, "Home")
        XCTAssertEqual(try testBed.text(of: "Lecture.md", in: home), "Home")
    }

    /// The drafts are read last, and another vault may be open once they are: its note of the name lost its tab.
    func testAVaultOpenedAsADeletionLooksForDraftsKeepsItsNoteOfTheSameName() async throws {
        let (workspace, home) = try await testBed.openedWorkspace(files: ["Lecture.md": "Home"])
        try await testBed.open("Lecture.md", in: workspace)
        let university = try testBed.makeVault(files: [".obsidian/app.json": #"{"trashOption":"local"}"#, "Lecture.md": "University"])
        try await workspace.openFolderAsVault(university)
        let mayRead = DispatchSemaphore(value: 0)
        let draftsHeld = workspace.processServices.unsavedDrafts.enqueue { mayRead.wait() }
        let deleting = Task { await workspace.delete(try VaultPath("Lecture.md")) }
        try await waitUntil("the note to be deleted") { workspace.fileUndo.offer != nil }

        let opening = Task { try await workspace.openFolderAsVault(home) }
        try await waitUntil("the other vault to open") {
            workspace.markdownSession?.text == "Home" || workspace.layout.activeTab.path?.rawValue == "Lecture.md"
        }
        mayRead.signal()
        await draftsHeld.value
        try await deleting.value
        try await opening.value

        XCTAssertEqual(workspace.layout.allTabs.map(\.path), [try VaultPath("Lecture.md")])
        XCTAssertFalse(FileManager.default.fileExists(atPath: university.appendingPathComponent("Lecture.md").path))
        XCTAssertEqual(try testBed.text(of: "Lecture.md", in: home), "Home")
    }

    func testMovingAFileThatIsNotOpenChangesNoSelection() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Open.md": "Open.", "Elsewhere.md": "Elsewhere."])
        try await testBed.open("Open.md", in: workspace)

        workspace.followMoveInNavigation(from: try VaultPath("Elsewhere.md"), to: try VaultPath("Moved.md"))

        XCTAssertFalse(workspace.takeSelectionChangeFromFileManagement(), "Nothing changed, so a later change of selection is not mistaken for this one.")
    }

    func testOpeningAFileAfterARenameCountsAsOpeningAgain() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Old.md": "Old.", "Other.md": "Other."])
        try await waitUntil { workspace.hasCompletedIndexScan }
        try await testBed.open("Old.md", in: workspace)
        await workspace.rename(try VaultPath("Old.md"), to: "New")
        _ = workspace.takeSelectionChangeFromFileManagement()

        try await testBed.open("Other.md", in: workspace)

        XCTAssertFalse(workspace.takeSelectionChangeFromFileManagement())
    }

    /// HUNT-193: the password of an unlocked PDF was kept under its old path.
    func testAnUnlockedPDFsPasswordFollowsItWhenItIsRenamedOrItsFolderMoves() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Course/Slides.pdf": "not read", "Other.pdf": "not read"])
        workspace.pdfPasswords[try VaultPath("Course/Slides.pdf")] = "secret"
        workspace.pdfPasswords[try VaultPath("Other.pdf")] = "kept"

        workspace.followMoveInNavigation(from: try VaultPath("Course"), to: try VaultPath("Archive/Course"))
        workspace.followMoveInNavigation(from: try VaultPath("Archive/Course/Slides.pdf"), to: try VaultPath("Archive/Course/Lecture.pdf"))

        XCTAssertEqual(workspace.pdfPasswords[try VaultPath("Archive/Course/Lecture.pdf")], "secret")
        XCTAssertNil(workspace.pdfPasswords[try VaultPath("Course/Slides.pdf")])
        XCTAssertEqual(workspace.pdfPasswords[try VaultPath("Other.pdf")], "kept", "A file that did not move keeps its password under its own path.")
        XCTAssertEqual(workspace.pdfPasswords.count, 2)
    }

    /// HUNT-198: a closed tab's file deleted in another app was popped and failed with an
    /// alert, and the entry was gone; the closed tab before it is reopened.
    func testReopenClosedTabSkipsAFileDeletedInAnotherApp() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Kept.md": "Kept.", "Gone.md": "Gone.", "Staying.md": "Staying."])
        try await testBed.open("Staying.md", in: workspace)
        let keptTab = try await testBed.open("Kept.md", in: workspace, placement: .newTab)
        let goneTab = try await testBed.open("Gone.md", in: workspace, placement: .newTab)
        await workspace.closeTab(keptTab)
        await workspace.closeTab(goneTab)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Gone.md"))
        workspace.errorMessage = nil

        await workspace.reopenClosedTab()

        XCTAssertNil(workspace.errorMessage, "No alert for the file that is gone.")
        XCTAssertEqual(workspace.selection?.rawValue, "Kept.md")
        XCTAssertFalse(workspace.layout.canReopenClosedTab, "Gone.md is dropped from the closed tabs, not kept for another try.")
    }
}
