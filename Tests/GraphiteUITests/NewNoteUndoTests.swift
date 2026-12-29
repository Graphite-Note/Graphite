/**
 * File: NewNoteUndoTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: A note New Note made at once is taken back by Undo while it is empty and asked about once it is written in;
 *              what a person feels as something is done; and the row marked while its file is opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class NewNoteUndoTests: XCTestCase {
    private var commitCount = 0

    private func makeWorkspace(files: [String: String] = [:]) async throws -> (WorkspaceModel, URL) {
        let vault = try TemporaryVault.make(prefix: "NewNoteUndo", files: files, for: self).root.resolvingSymlinksInPath()
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        workspace.vaultSettings.deletionMethod = .vaultTrash
        workspace.commitFeedback = CommitFeedback { [weak self] in self?.commitCount += 1 }
        return (workspace, vault)
    }

    private func makeNewNote(in workspace: WorkspaceModel) async throws {
        XCTAssertNil(workspace.creationSheet(.note, offersUndo: true), "A plain note is made at once.")
        try await waitUntil("the note is made") { workspace.fileUndo.offer != nil }
    }

    func testUndoTakesAnEmptyNewNoteAwayAndClosesIt() async throws {
        let (workspace, vault) = try await makeWorkspace()
        try await makeNewNote(in: workspace)
        let note = vault.appendingPathComponent("Untitled.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: note.path))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Made “Untitled”")
        XCTAssertEqual(workspace.fileUndo.lastAction?.historyName, "New Note “Untitled”")
        XCTAssertEqual(commitCount, 1)

        await workspace.undoLastFileAction()

        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        XCTAssertNil(workspace.selection)
        XCTAssertNil(workspace.fileUndo.offer, "Taking the note away does not offer to undo that.")
        XCTAssertEqual(commitCount, 2)
    }

    func testANewNoteWrittenInMeanwhileIsAskedAbout() async throws {
        let (workspace, vault) = try await makeWorkspace()
        try await makeNewNote(in: workspace)
        workspace.markdownSession?.text = "Kept"

        await workspace.undoLastFileAction()

        XCTAssertEqual(workspace.deletionQuestions.item, try VaultPath("Untitled.md"))
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Untitled.md"), encoding: .utf8), "Kept")
    }

    /// Undo put a folder back without the look it had: on the iPad its picture was gone.
    func testAFolderPutBackByUndoHasItsLookAgain() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Trips/Lisbon/Note.md": "x"])
        let store = try XCTUnwrap(workspace.store), trips = try VaultPath("Trips"), lisbon = try VaultPath("Trips/Lisbon")
        let picture = try await store.saveFolderPicture(Data("tram".utf8))
        let look = FolderStyle(color: .blue, mark: .picture(FolderPicture(path: picture, layout: .onFolder)))
        _ = try await store.updateFolderStyles { @Sendable styles in styles.setStyle(look, for: lisbon) }
        let location = try picture.url(in: vault)

        await workspace.delete(trips)
        try await waitUntil("the look is forgotten") { !FileManager.default.fileExists(atPath: location.path) }
        await workspace.undoLastFileAction()

        XCTAssertNil(workspace.errorMessage)
        let style = try await store.folderStyles().style(for: lisbon)
        XCTAssertEqual(style, look)
        XCTAssertTrue(FileManager.default.fileExists(atPath: location.path))
    }

    func testABookmarkIsFeltAsItIsMadeAndRemoved() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a"])
        await workspace.toggleBookmark(try VaultPath("A.md"))
        XCTAssertEqual(commitCount, 1)
        await workspace.toggleBookmark(try VaultPath("A.md"))
        XCTAssertEqual(commitCount, 2)
    }

    // MARK: The row of a file being opened

    /// The rows seen marked, held where the observation's callback may write.
    @MainActor private final class MarkedRows {
        var paths: [VaultPath?] = []
    }

    func testAFileIsMarkedAsBeingOpenedOnlyWhileItIs() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a"])
        let path = try VaultPath("A.md")
        let marked = MarkedRows()
        func follow() {
            withObservationTracking { _ = workspace.fileBeingOpened } onChange: {
                Task { @MainActor in marked.paths.append(workspace.fileBeingOpened) }
            }
        }
        follow()
        await workspace.open(path)
        XCTAssertFalse(marked.paths.isEmpty, "The row is marked before the note is loaded.")
        XCTAssertNil(workspace.fileBeingOpened)
        XCTAssertEqual(workspace.selection, path)
    }

    /// The mark was set with the loading, which kept it from being drawn: the row stood unmarked until the note slid in.
    func testARowTappedIsMarkedAtOnceAndItsFileOpensOnceTheMarkIsDrawn() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a"])
        let path = try VaultPath("A.md")
        var selectionAsTheMarkWasDrawn: VaultPath?
        var markAsItWasDrawn: VaultPath?
        let opening = workspace.openFromFileList(path) {
            selectionAsTheMarkWasDrawn = workspace.selection
            markAsItWasDrawn = workspace.fileBeingOpened
        }
        XCTAssertEqual(workspace.fileBeingOpened, path, "Marked in the tap itself.")
        await opening.value
        XCTAssertEqual(markAsItWasDrawn, path)
        XCTAssertNil(selectionAsTheMarkWasDrawn, "Nothing opens before the mark is on screen.")
        XCTAssertEqual(workspace.selection, path)
        XCTAssertNil(workspace.fileBeingOpened)
    }

    func testTheLastOfTwoRowsTappedOpens() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b"])
        let first = workspace.openFromFileList(try VaultPath("A.md")) {}
        let second = workspace.openFromFileList(try VaultPath("B.md")) {}
        await first.value
        await second.value
        XCTAssertEqual(workspace.selection?.rawValue, "B.md")
        XCTAssertEqual(workspace.history.entries.map(\.rawValue), ["B.md"], "The first never opened.")
    }

    // MARK: Undo over the new note

    func testUndoIsOfferedOverTheNewNoteOnlyWhileItIsEmptyAndInFront() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a"])
        try await makeNewNote(in: workspace)
        let offer = try XCTUnwrap(workspace.fileUndo.offer)
        XCTAssertTrue(workspace.isOfferForEmptyOpenNote(offer))
        workspace.markdownSession?.text = "S"
        XCTAssertFalse(workspace.isOfferForEmptyOpenNote(offer), "The first letter takes the bar away.")
        workspace.markdownSession?.text = ""
        await workspace.open(try VaultPath("A.md"))
        XCTAssertFalse(workspace.isOfferForEmptyOpenNote(offer), "Another note is in front.")
    }

    /// The new note's tab went with it, and a note of another tab came in front.
    func testUndoOverTheNewNoteLeadsBackToTheNoteBefore() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b"])
        await workspace.open(try VaultPath("B.md"))
        await workspace.open(try VaultPath("A.md"))
        try await makeNewNote(in: workspace)

        let hasNoteBefore = await workspace.undoNewNoteInFront()

        XCTAssertTrue(hasNoteBefore)
        XCTAssertEqual(workspace.selection?.rawValue, "A.md")
        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "A.md")
        XCTAssertFalse(workspace.history.entries.map(\.rawValue).contains("Untitled.md"), "Forward does not lead to a note that is gone.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Untitled.md").path))
        XCTAssertNil(workspace.errorMessage)
    }

    func testUndoOverAFirstNewNoteHasNoNoteToGoBackTo() async throws {
        let (workspace, _) = try await makeWorkspace()
        try await makeNewNote(in: workspace)
        let hasNoteBefore = await workspace.undoNewNoteInFront()
        XCTAssertFalse(hasNoteBefore)
        XCTAssertNil(workspace.selection)
    }

    func testAFileThatCannotBeOpenedLeavesNoRowMarked() async throws {
        let (workspace, _) = try await makeWorkspace()
        await workspace.open(try VaultPath("Missing.md"))
        XCTAssertNil(workspace.fileBeingOpened)
    }
}
