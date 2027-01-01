/**
 * File: FilesAndSavedDataTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The section "Files and saved data" of the bug hunt, through `WorkspaceModel` against real
 *              temporary vault folders: renames and moves, windows on two vaults, versions, recovery.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 31/12/2026
 */

import Synchronization
import XCTest
import PDFKit
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class FilesAndSavedDataTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    // MARK: HUNT-083: names a Wikilink cannot hold

    func testRenamingAnImageToANameAWikilinkCannotHoldIsRefusedAndNothingMoves() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["photo.png": "image", "Note.md": "![[photo.png]]"])
        await workspace.rename(try VaultPath("photo.png"), to: "photo #2")
        XCTAssertTrue(workspace.errorMessage?.contains("Wikilink") == true)
        XCTAssertEqual(try text(of: "Note.md", in: vault), "![[photo.png]]")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("photo.png").path))
    }

    /// A link that spelled the folder names the note without it (HUNT-862); the rename was refused before.
    func testAFolderNameAWikilinkCannotHoldIsLeftOutOfTheLinksThatSpelledIt() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["CS/Note.md": "body", "Linker.md": "[[CS/Note]]"])
        await renameAnsweringUpdateLinks(try VaultPath("CS"), to: "C#", in: workspace)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Note]]")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("C#/Note.md").path))

        let (otherWorkspace, otherVault) = try await makeWorkspace(files: ["CS/Note.md": "body", "Linker.md": "[[Note]]"])
        await otherWorkspace.rename(try VaultPath("CS"), to: "C#")
        XCTAssertNil(otherWorkspace.errorMessage, "A link by name does not spell the folder.")
        XCTAssertEqual(try text(of: "Linker.md", in: otherVault), "[[Note]]")
        XCTAssertTrue(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent("C#/Note.md").path))
    }

    func testAMarkdownLinkHoldsSuchANameEncoded() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["photo.png": "image", "Note.md": "![a](photo.png) ![b](<photo.png>)"])
        await renameAnsweringUpdateLinks(try VaultPath("photo.png"), to: "photo #2", in: workspace)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Note.md", in: vault), "![a](photo%20%232.png) ![b](<photo %232.png>)")
    }

    // MARK: HUNT-084: a rename right after a big move

    func testARenameRightAfterMovingAFolderUpdatesTheMovedNotes() async throws {
        var files = ["Target.md": "target"]
        for number in 0..<120 { files["Big/Note \(number).md"] = "[[Target]]" }
        let (workspace, vault) = try await makeWorkspace(files: files)
        await renameAnsweringUpdateLinks(try VaultPath("Big"), to: "Moved", in: workspace)
        await renameAnsweringUpdateLinks(try VaultPath("Target.md"), to: "Renamed", in: workspace)
        XCTAssertNil(workspace.errorMessage)
        for number in 0..<120 { XCTAssertEqual(try text(of: "Moved/Note \(number).md", in: vault), "[[Renamed]]") }
    }

    // MARK: HUNT-085: a rename that only changes capitals

    func testARenameThatOnlyChangesCapitalsLeavesOneIndexRow() async throws {
        // On a case-sensitive volume the old spelling is simply gone; the outcome is the same.
        let (workspace, _) = try await makeWorkspace(files: ["notes/idea.md": "body", "Other/Linker.md": "[[idea]]"])
        await renameAnsweringUpdateLinks(try VaultPath("notes/idea.md"), to: "Idea", in: workspace)
        await workspace.vaultChangesInTurn.indexRefreshFollowingMoves?.value
        let index = try XCTUnwrap(workspace.index)
        let paths = try await index.paths(inside: try VaultPath("notes"))
        XCTAssertEqual(paths.map(\.rawValue), ["notes/Idea.md"])
        let resolution = try await index.resolve("idea", from: try VaultPath("Other/Linker.md"))
        XCTAssertEqual(resolution.map(\.rawValue), ["notes/Idea.md"])
    }

    // MARK: HUNT-089: windows on two vaults

    /// Both vaults have the path. The drop used to move the receiving vault's own file.
    func testADropFromAnotherVaultCopiesTheFileAndLeavesThisVaultsOwnFileAlone() async throws {
        let (receiving, receivingVault) = try await makeWorkspace(files: ["Daily.md": "receiving vault", "Folder/Keep.md": ""])
        let sendingVault = try makeVault(files: ["Daily.md": "sending vault"])
        let item = VaultItemTransfer(path: "Daily.md", vaultRoot: sendingVault)

        XCTAssertTrue(receiving.takeDroppedItems([item], into: try VaultPath("Folder")))
        try await waitUntil { FileManager.default.fileExists(atPath: receivingVault.appendingPathComponent("Folder/Daily.md").path) }

        XCTAssertEqual(try text(of: "Daily.md", in: receivingVault), "receiving vault")
        XCTAssertEqual(try text(of: "Folder/Daily.md", in: receivingVault), "sending vault")
        XCTAssertEqual(try text(of: "Daily.md", in: sendingVault), "sending vault", "The original stays.")
    }

    func testADropFromThisVaultMovesTheFile() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Daily.md": "text", "Folder/Keep.md": ""])
        let item = VaultItemTransfer(path: "Daily.md", vaultRoot: vault)
        XCTAssertTrue(workspace.takeDroppedItems([item], into: try VaultPath("Folder")))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Folder/Daily.md").path) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Daily.md").path))
    }

    func testATransferSaysWhichVaultItCameFromAndAnOldOneCountsAsThisVaults() throws {
        let vault = URL(fileURLWithPath: "/tmp/Vault A")
        let item = VaultItemTransfer(path: "Note.md", vaultRoot: vault)
        let decoded = try JSONDecoder().decode(VaultItemTransfer.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(decoded.path(inVaultAt: vault), try VaultPath("Note.md"))
        XCTAssertNil(decoded.path(inVaultAt: URL(fileURLWithPath: "/tmp/Vault B")))
        XCTAssertTrue(decoded.isFromAnotherVault(than: URL(fileURLWithPath: "/tmp/Vault B")))
        let withoutVault = try JSONDecoder().decode(VaultItemTransfer.self, from: Data(#"{"path":"Note.md"}"#.utf8))
        XCTAssertEqual(withoutVault.path(inVaultAt: vault), try VaultPath("Note.md"))
    }

    // MARK: HUNT-091: moved by another app or window

    /// A real coordinated move, as Files or another window makes, reported to the open window.
    func testANoteMovedElsewhereFollowsInTheTabWithItsUnsavedText() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "saved and typed"

        try coordinatedMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Renamed.md"))

        let renamed = try VaultPath("Renamed.md")
        try await waitUntil { workspace.selection == renamed }
        try await waitUntil { (try? self.text(of: "Renamed.md", in: vault)) == "saved and typed" }
        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture.md").path))
    }

    /// The file changed as it moved: the text goes beside it, so neither is lost.
    func testUnsavedTextGoesBesideAFileThatAlsoChanged() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "typed"
        try Data("changed elsewhere".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Renamed.md"))

        await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Renamed.md"))

        XCTAssertEqual(try text(of: "Renamed.md", in: vault), "changed elsewhere")
        XCTAssertEqual(try text(of: "Renamed Graphite edits.md", in: vault), "typed")
    }

    /// A file saved by moving a new one over its name has not moved.
    func testASaveByReplacingIsNotAMove() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved", "Backup.md": "older"])
        await workspace.open(try VaultPath("Lecture.md"))
        await workspace.followExternalMove(from: vault.appendingPathComponent("Lecture.md"), to: vault.appendingPathComponent("Backup.md"))
        XCTAssertEqual(workspace.selection, try VaultPath("Lecture.md"))
    }

    func testAFolderMovedElsewhereTakesItsTabsAlong() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Course/Week/Lecture.md": "saved", "Other.md": ""])
        await workspace.open(try VaultPath("Course/Week/Lecture.md"))
        try coordinatedMove(from: vault.appendingPathComponent("Course"), to: vault.appendingPathComponent("Moved"))
        let moved = try VaultPath("Moved/Week/Lecture.md")
        try await waitUntil { workspace.selection == moved }
    }

    // MARK: HUNT-093: a rename keeps the place

    func testRenamingTheOpenNoteKeepsItsPlace() async throws {
        let body = String(repeating: "A line of the lecture.\n", count: 200)
        let (workspace, _) = try await makeWorkspace(files: ["Lecture.md": body, "Other.md": ""])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.returnTo(NotePlace(topLocation: 2_000, selectionLocation: 2_100, selectionLength: 0))

        await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed")
        let renamed = try VaultPath("Renamed.md")
        try await waitUntil { workspace.selection == renamed }
        await workspace.open(renamed)

        let reopened = try XCTUnwrap(workspace.markdownSession)
        XCTAssertEqual(reopened.path, renamed)
        XCTAssertEqual(reopened.selection.location, 2_100, "The cursor stays where it was.")
        XCTAssertEqual(reopened.savedScrollLocation, 2_000, "The note shows the line it showed.")
    }

    // MARK: HUNT-094: copies off the store

    /// A save does not wait for a folder copy, which used to run on the store's actor. The copy appears whole once it has
    /// ended, so it is held here, at its reading of the folder, until the save has gone through.
    func testASaveDoesNotWaitForAFolderCopy() async throws {
        let vault = try makeVault(files: ["Note.md": "text", "Large/One.txt": "file", "Large/Two.txt": "file"])
        let store = VaultStore(root: vault)
        let path = try VaultPath("Note.md"), folderPath = try VaultPath("Large")
        let revision = try await store.read(path).revision
        let hold = FolderHold(vault.appendingPathComponent("Large"))
        defer { hold.release() }
        try await waitUntil("the folder is held") { hold.isHeld }

        let copying = Task.immediate { try await store.duplicate(folderPath) }
        var isSaved = false
        let saving = Task {
            _ = try await store.save(Data("saved during the copy".utf8), at: path, expecting: .revision(revision))
            isSaved = true
        }
        try await waitUntil("the save goes through while the copy is held") { isSaved }
        let copyFolder = vault.appendingPathComponent("Large 1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: copyFolder.path), "The copy is still held.")

        hold.release()
        try await saving.value
        _ = try await copying.value
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: copyFolder.path)), ["One.txt", "Two.txt"])
    }

    /// Holds a folder as an app writing in it does: whatever reads it with file coordination waits until it is released.
    private final class FolderHold: Sendable {
        private let holding = Mutex(false)
        private let end = DispatchSemaphore(value: 0)
        var isHeld: Bool { holding.withLock { isHolding in isHolding } }

        init(_ folder: URL) {
            Thread.detachNewThread { [self] in
                NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: nil) { _ in
                    holding.withLock { isHolding in isHolding = true }
                    end.wait()
                }
            }
        }

        func release() { end.signal() }
    }

    // MARK: HUNT-090: choosing a version while in conflict

    func testChoosingAVersionOfANoteInConflictKeepsTheUnsavedTextAndWorks() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        let lecture = try VaultPath("Lecture.md")
        let conflictVersions = try FakeConflictVersionStore()
        workspace.conflictVersions.store = conflictVersions
        let location = vault.appendingPathComponent("Lecture.md")
        let version = try conflictVersions.addVersion(of: location, contents: Data("kept version".utf8), deviceName: "Mac", modified: .now)
        await workspace.open(lecture)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "typed"
        try Data("other device".utf8).write(to: location)
        await note.checkExternalChange()
        XCTAssertTrue(note.hasExternalConflict)

        let listing = try await workspace.conflictVersionListing(of: lecture)
        try await workspace.replaceCurrentVersion(of: lecture, with: version, listedIn: listing)

        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "kept version")
        XCTAssertEqual(try text(of: "Lecture Graphite edits.md", in: vault), "typed", "The unsaved text is not lost.")
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertEqual(note.text, "kept version")
    }

    // MARK: HUNT-099: ink on a PDF that is moving

    func testEditsOfAnOpenPDFMadeWhileItMovedGoToACopyBesideIt() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Other.md": ""])
        let location = vault.appendingPathComponent("Handout.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        await workspace.open(try VaultPath("Handout.pdf"))
        let pdf = try XCTUnwrap(workspace.tabDocuments.values.compactMap(\.pdfSession).first)
        try await pdf.importPages(from: location, at: 1)
        XCTAssertTrue(pdf.hasUnsavedChanges)
        // The first save happens before the move; the edit below is one made during it.
        let copyLocation = try await pdf.saveSeparateCopy(inFolder: vault.appendingPathComponent("Moved Folder"))
        XCTAssertEqual(copyLocation.deletingLastPathComponent().lastPathComponent, "Moved Folder")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copyLocation.path))
    }

    /// A real rename of the PDF's folder, long enough to edit the PDF during it: 2,000 notes
    /// link to the PDF, so the move rewrites them before the tab follows. The edit made while
    /// the move runs goes on with the tab, and is saved in the PDF at its new place.
    func testAnEditOfAnOpenPDFMadeWhileItsFolderIsRenamedIsSavedAtTheNewPlace() async throws {
        var files = ["Other.md": ""]
        for number in 0..<2_000 { files["Notes/Note \(number).md"] = "[[Course/Handout.pdf]]" }
        let vault = try makeVault(files: files)
        let course = vault.appendingPathComponent("Course")
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: true)
        try writeEmptyPDF(at: course.appendingPathComponent("Handout.pdf"))
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        await workspace.open(try VaultPath("Course/Handout.pdf"))
        let pdf = try XCTUnwrap(workspace.tabDocuments.values.compactMap(\.pdfSession).first)

        await workspace.rename(try VaultPath("Course"), to: "Course 2026")
        let question = try XCTUnwrap(workspace.linkUpdateQuestions.current, "Graphite asks whether to update the 2,000 links")
        // Made while the question is open: saved before anything moves.
        try pdf.rotatePages([0], clockwise: true)
        var hasMoveEnded = false
        let answering = Task {
            await workspace.resolve(question, updatesLinks: true)
            hasMoveEnded = true
        }
        try await waitUntil("the edit made before the move is saved") { !pdf.hasUnsavedChanges }
        XCTAssertFalse(hasMoveEnded, "The move is still rewriting links")
        XCTAssertTrue(workspace.tabDocuments.values.contains { document in document.pdfSession === pdf }, "The tab still has the session")
        // Made while the move runs.
        try pdf.rotatePages([0], clockwise: true)
        await answering.value

        let movedFolder = vault.appendingPathComponent("Course 2026")
        XCTAssertTrue(workspace.tabDocuments.values.contains { document in document.pdfSession === pdf }, "The PDF goes on in its tab")
        try await pdf.save()
        let pdfsBeside = try FileManager.default.contentsOfDirectory(at: movedFolder, includingPropertiesForKeys: nil).filter { location in location.pathExtension == "pdf" }
        let rotations = pdfsBeside.compactMap { location in PDFDocument(url: location)?.page(at: 0)?.rotation }
        XCTAssertEqual(rotations, [180], "The edits made before and during the move are in the PDF: \(pdfsBeside.map(\.lastPathComponent))")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Notes/Note 1999.md", in: vault), "[[Course 2026/Handout.pdf]]")
    }

    /// The PDF is open in another window than the one that renames its folder. A save there during the move failed, as the file had
    /// left its place, and what was changed went to a copy.
    func testAPDFOpenInAnotherWindowIsSavedAtItsNewPlaceDuringARename() async throws {
        let vault = try makeVault(files: ["Other.md": ""])
        let folder = vault.appendingPathComponent("Course"), movedFolder = vault.appendingPathComponent("Course 2026")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeEmptyPDF(at: folder.appendingPathComponent("Handout.pdf"))
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await otherWindow.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished && otherWindow.indexScan.hasFinished }
        await otherWindow.open(try VaultPath("Course/Handout.pdf"))
        let pdf = try XCTUnwrap(otherWindow.pdfSession)

        // What `completeMove` does, with the save coming once the folder has left its place.
        let course = try VaultPath("Course"), movedCourse = try VaultPath("Course 2026")
        let heldSaves = workspace.holdSavesOfOpenNotes(inside: course)
        try pdf.rotatePages([0], clockwise: true)
        try FileManager.default.moveItem(at: folder, to: movedFolder)
        let saving = Task { try await pdf.save() }
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(pdf.hasUnsavedChanges, "The save waits for the move")
        workspace.followMoveInNavigation(from: course, to: movedCourse)
        heldSaves.release()
        try await saving.value

        XCTAssertFalse(pdf.hasUnsavedChanges)
        XCTAssertNil(pdf.errorMessage)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: movedFolder.path), ["Handout.pdf"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        let movedLocation = movedFolder.appendingPathComponent("Handout.pdf")
        XCTAssertEqual(PDFDocument(url: movedLocation)?.page(at: 0)?.rotation, 90)

        // The other window hears of the move later, and its tab goes on with the PDF, whose Undo is kept.
        otherWindow.followMoveInNavigation(from: course, to: movedCourse)
        XCTAssertEqual(otherWindow.tabDocuments.values.compactMap(\.loadedPath).map(\.rawValue), ["Course 2026/Handout.pdf"])
        XCTAssertTrue(otherWindow.pdfSession === pdf)
        pdf.undoManager.undo()
        try await pdf.save()
        XCTAssertEqual(PDFDocument(url: movedLocation)?.page(at: 0)?.rotation, 0)
    }

    /// A move that failed left the file where it was: what waited for it is saved there.
    func testAPDFWhoseMoveFailedIsSavedWhereItIs() async throws {
        let vault = try makeVault(files: ["Other.md": ""])
        let location = vault.appendingPathComponent("Handout.pdf")
        try writeEmptyPDF(at: location)
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        await workspace.open(try VaultPath("Handout.pdf"))
        let pdf = try XCTUnwrap(workspace.pdfSession)
        let heldSaves = workspace.holdSavesOfOpenNotes(inside: try VaultPath("Handout.pdf"))
        try pdf.rotatePages([0], clockwise: true)
        let saving = Task { try await pdf.save() }
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(pdf.hasUnsavedChanges, "The save waits for the move")
        heldSaves.release()
        try await saving.value
        XCTAssertEqual(PDFDocument(url: location)?.page(at: 0)?.rotation, 90)
        XCTAssertNil(pdf.moveHold)
    }

    /// Renaming an open PDF, or its folder, loaded it again: Undo knew nothing of the pages turned or the ink written before.
    func testARenamedPDFKeepsItsUndoOnBothSidesAndSavesAtItsNewPlace() async throws {
        let vault = try makeVault(files: ["Other.md": ""])
        let course = vault.appendingPathComponent("Course")
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: true)
        try writeEmptyPDF(at: course.appendingPathComponent("Handout.pdf"))
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        let handout = try VaultPath("Course/Handout.pdf"), slides = try VaultPath("Course/Slides.pdf"), movedSlides = try VaultPath("Course 2026/Slides.pdf")
        await workspace.open(handout)
        await workspace.open(handout, placement: .otherGroup)
        let pdf = try XCTUnwrap(workspace.pdfSession)
        try pdf.rotatePages([0], clockwise: true)

        await workspace.rename(handout, to: "Slides")
        XCTAssertEqual(workspace.tabDocuments.values.map(\.loadedPath), [slides, slides])
        await workspace.rename(try VaultPath("Course"), to: "Course 2026")
        XCTAssertEqual(workspace.tabDocuments.values.map(\.loadedPath), [movedSlides, movedSlides])
        XCTAssertTrue(workspace.tabDocuments.values.allSatisfy { document in document.pdfSession === pdf }, "Both sides go on with the PDF")

        let movedLocation = vault.appendingPathComponent("Course 2026/Slides.pdf")
        XCTAssertEqual(PDFDocument(url: movedLocation)?.page(at: 0)?.rotation, 90)
        pdf.undoManager.undo()
        try await pdf.save()
        XCTAssertEqual(PDFDocument(url: movedLocation)?.page(at: 0)?.rotation, 0, "The step undone is saved at the new place")

        // A PDF the tab showed before the note it shows now goes on too.
        await workspace.open(try VaultPath("Other.md"))
        await workspace.rename(movedSlides, to: "Handout")
        await workspace.open(try VaultPath("Course 2026/Handout.pdf"))
        XCTAssertTrue(workspace.pdfSession === pdf)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent("Course 2026").path), ["Handout.pdf"])
        XCTAssertNil(workspace.errorMessage)
    }

    /// The Finder or another window renames the PDF: what was drawn and not saved yet goes to the file at its new place.
    func testAPDFRenamedByAnotherAppIsSavedAtItsNewPlace() async throws {
        let vault = try makeVault(files: ["Other.md": ""])
        let oldLocation = vault.appendingPathComponent("Handout.pdf"), newLocation = vault.appendingPathComponent("Slides.pdf")
        try writeEmptyPDF(at: oldLocation)
        let workspace = WorkspaceModel(processServices: processServices, clock: ManualClock())
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Handout.pdf"))
        let pdf = try XCTUnwrap(workspace.pdfSession)
        try pdf.rotatePages([0], clockwise: true)
        try FileManager.default.moveItem(at: oldLocation, to: newLocation)
        await workspace.followExternalMove(from: oldLocation, to: newLocation)
        XCTAssertTrue(workspace.pdfSession === pdf)
        XCTAssertFalse(pdf.hasExternalConflict)
        try await pdf.save()
        XCTAssertEqual(PDFDocument(url: newLocation)?.page(at: 0)?.rotation, 90)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldLocation.path))
        XCTAssertNil(workspace.errorMessage)
    }

    /// The pane of a tab counts its PDF among those the window shows. What was changed and not saved yet as the PDF was renamed went
    /// to a copy too, and was then held for saved: the PDF itself never got it.
    func testAPDFShownInAPaneTakesItsChangesToItsNewPlaceWithoutACopy() async throws {
        let vault = try makeVault(files: ["Other.md": ""])
        let oldLocation = vault.appendingPathComponent("Handout.pdf"), newLocation = vault.appendingPathComponent("Slides.pdf")
        try writeEmptyPDF(at: oldLocation)
        let workspace = WorkspaceModel(processServices: processServices, clock: ManualClock())
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Handout.pdf"))
        let pdf = try XCTUnwrap(workspace.pdfSession)
        workspace.embeddedPDFSessions.add(pdf) // As `PDFPane` does.
        try pdf.rotatePages([0], clockwise: true)
        try FileManager.default.moveItem(at: oldLocation, to: newLocation)
        await workspace.followExternalMove(from: oldLocation, to: newLocation)
        XCTAssertNil(workspace.errorMessage)
        try await pdf.save()
        XCTAssertEqual(PDFDocument(url: newLocation)?.page(at: 0)?.rotation, 90)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".pdf") }, ["Slides.pdf"])

        // An embed of the PDF at its new place still has the tab's changes saved before it is written on.
        try pdf.rotatePages([0], clockwise: true)
        let embed = try await workspace.embeddedPDFSessions.openSession(at: newLocation)
        workspace.embeddedPDFSessions.add(embed)
        _ = try await workspace.embeddedPDFSessions.prepareToAnnotate(embed)
        XCTAssertFalse(pdf.hasUnsavedChanges)
        XCTAssertEqual(PDFDocument(url: newLocation)?.page(at: 0)?.rotation, 180)
        workspace.embeddedPDFSessions.remove(pdf)
        XCTAssertTrue(workspace.embeddedPDFSessions.otherSessions(showing: newLocation, besides: embed).isEmpty, "The pane that went is not counted")
    }

    /// The version another device wrote was read from the old place, and the PDF went on there once it was shown.
    func testAPDFRenamedWhileItsNewVersionIsReadIsSavedAtItsNewPlace() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Other.md": ""])
        let location = vault.appendingPathComponent("Handout.pdf")
        try writeEmptyPDF(at: location)
        await workspace.open(try VaultPath("Handout.pdf"))
        try writeEmptyPDF(at: location, pageCount: 2)
        await workspace.checkOpenDocumentsForExternalChanges { location, password in
            let newVersion = try await workspace.openPDFSession(at: location, password: password)
            await workspace.rename(try VaultPath("Handout.pdf"), to: "Slides")
            return newVersion
        }
        let pdf = try XCTUnwrap(workspace.pdfSession)
        XCTAssertEqual(pdf.pageCount, 2)
        XCTAssertEqual(pdf.location.lastPathComponent, "Slides.pdf")
        try pdf.rotatePages([1], clockwise: true)
        try await pdf.save()
        XCTAssertEqual(PDFDocument(url: vault.appendingPathComponent("Slides.pdf"))?.page(at: 1)?.rotation, 90)
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.path))
    }

    private func writeEmptyPDF(at location: URL, pageCount: Int = 1) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for _ in 0..<pageCount {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
    }

    // MARK: HUNT-100: a move that takes a while

    func testAskingToMoveAnItemAlreadyMovingSaysSo() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Lecture.md": "text", "Other.md": ""])
        let path = try VaultPath("Lecture.md")
        let destination = try VaultPath("Renamed.md")
        let outcome = await workspace.movesUnderWay.including(path) { await workspace.move(path, to: destination) }
        XCTAssertEqual(outcome, .refused(.alreadyMoving))
        XCTAssertEqual(workspace.notice, FileMoveRefusal.alreadyMoving.message)
    }

    func testAMoveThatTakesAWhileSaysSoUntilItEnds() async throws {
        let clock = ManualClock()
        let vault = try makeVault(files: ["Lecture.md": "text", "Other.md": ""])
        let workspace = WorkspaceModel(processServices: processServices, clock: clock)
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        let stopShowing = workspace.movesUnderWay.startShowingProgress(of: try VaultPath("Lecture.md"))
        XCTAssertNil(workspace.notice, "A quick move says nothing.")
        try await waitUntil { clock.pendingSleepDurations.contains(.seconds(1)) }
        clock.advance(by: .seconds(1))
        try await waitUntil { workspace.notice == "Moving “Lecture.md”…" }
        stopShowing()
        XCTAssertNil(workspace.notice)
    }

    /// A rename asked while this launch's scan runs waits for it, up to 10 s; the item kept its old name meanwhile with
    /// nothing saying the rename was under way (seen 2026-12-14, `Docs/Rename-speed-todo.md`).
    func testAMoveWaitingForTheScanSaysItIsMovingThenWhyItStopped() async throws {
        let clock = ManualClock()
        let vault = try makeVault(files: ["Lecture.md": "text", "Other.md": ""])
        let workspace = WorkspaceModel(processServices: processServices, clock: clock)
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        // As in the moments after a launch, the index complete from an earlier launch, before this launch's scan ends.
        workspace.indexScan.hasFinishedOnAnEarlierLaunch = true
        workspace.indexScan.hasFinished = false
        workspace.indexScan.willStart()
        let lecture = try VaultPath("Lecture.md")
        let renamed = try VaultPath("Renamed.md")
        let moving = Task { await workspace.move(lecture, to: renamed) }
        try await waitUntil("the move waits for the scan") {
            clock.pendingSleepDurations.contains(.seconds(1)) && clock.pendingSleepDurations.contains(.seconds(10))
        }
        XCTAssertTrue(workspace.movesUnderWay.paths.contains(lecture), "Asking again says it is already moving.")
        clock.advance(by: .seconds(1))
        try await waitUntil("the wait says the item is moving") { workspace.notice == "Moving “Lecture.md”…" }
        clock.advance(by: .seconds(9))
        let outcome = await moving.value
        XCTAssertEqual(outcome, .refused(.vaultStillBeingRead(movedName: "Lecture.md")))
        XCTAssertNil(workspace.notice)
        XCTAssertTrue(workspace.movesUnderWay.paths.isEmpty)
    }

    // MARK: HUNT-101: copies before deleting

    /// Pictures used to take up the limit of 500, leaving notes without a copy.
    func testDeletingAFolderCopiesItsNotesWhateverElseIsInIt() async throws {
        var files: [String: String] = [:]
        for number in 0..<600 { files["Course/picture \(number).png"] = "image" }
        files["Course/Lecture.md"] = "the only note"
        let (workspace, _) = try await makeWorkspace(files: files)
        workspace.preferences.setEnabled(.fileRecovery, true)
        let paths = try files.keys.map(VaultPath.init)
        await workspace.snapshotBeforeDeleting(paths)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        XCTAssertEqual(try fileRecovery.snapshots(for: try VaultPath("Course/Lecture.md")).count, 1)
    }

    /// The copies share one flush of the drive's cache at the end, which one that fails must not cut short.
    func testACopyThatFailsLeavesTheOthersOfTheFolder() async throws {
        let names = (0..<40).map { number in "Course/Lecture \(number).md" }
        let (workspace, _) = try await makeWorkspace(files: Dictionary(uniqueKeysWithValues: names.map { name in (name, "Text of \(name)") }))
        workspace.preferences.setEnabled(.fileRecovery, true)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        // A file where the note's folder of copies belongs: nothing can be written in it.
        let refused = try VaultPath(names[20])
        try fileRecovery.takeSnapshot(of: "earlier", for: refused, minimumInterval: 0)
        let folder = try XCTUnwrap(fileRecovery.snapshots(for: refused).first).location.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)

        await workspace.snapshotBeforeDeleting(try names.map(VaultPath.init))
        let copied = names.filter { name in name != refused.rawValue }
        XCTAssertEqual(Set(try fileRecovery.recoverableNotes().map(\.path.rawValue)), Set(copied))
        for name in copied { XCTAssertEqual(try fileRecovery.snapshots(for: try VaultPath(name)).map { copy in try fileRecovery.text(of: copy) }, ["Text of \(name)"]) }
    }

    /// Notes that are only in iCloud are downloaded for their copies, after the notes on this device are read; one that cannot
    /// be downloaded goes without a copy, and takes no other's with it.
    func testNotesOnlyInICloudAreDownloadedForTheirCopiesAfterTheOthers() async throws {
        let notesHere = (0..<40).map { number in "Course/Lecture \(number).md" }
        // Before the lectures by name, so that a group read in one go would begin with them.
        let notesInTheCloud = (0..<5).map { number in "Course/Cloud \(number).md" }
        let names = notesHere + notesInTheCloud
        let (workspace, vault) = try await makeWorkspace(files: Dictionary(uniqueKeysWithValues: names.map { name in (name, "Text of \(name)") }))
        workspace.preferences.setEnabled(.fileRecovery, true)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        let filesRead = Mutex<[String]>([])
        workspace.store = VaultStore(root: vault, isOnlyInTheCloud: { location in location.lastPathComponent.hasPrefix("Cloud") }, readContents: { location in
            filesRead.withLock { names in names.append(location.lastPathComponent) }
            if location.lastPathComponent == "Cloud 2.md" { throw CocoaError(.ubiquitousFileUnavailable) }
            return try Data(contentsOf: location)
        })

        await workspace.snapshotBeforeDeleting(try names.map(VaultPath.init))

        let copied = names.filter { name in name != "Course/Cloud 2.md" }
        XCTAssertEqual(Set(try fileRecovery.recoverableNotes().map(\.path.rawValue)), Set(copied))
        for name in copied { XCTAssertEqual(try fileRecovery.snapshots(for: try VaultPath(name)).map { copy in try fileRecovery.text(of: copy) }, ["Text of \(name)"]) }
        let readings = filesRead.withLock { names in names }
        let firstDownload = try XCTUnwrap(readings.firstIndex { name in name.hasPrefix("Cloud") })
        XCTAssertEqual(firstDownload, 27, "The notes here of the first group of 32 are read before the first download.")
        XCTAssertEqual(Set(readings).count, names.count, "Every note is asked for.")
    }

    /// Deleting saves an open note first, and the copy of the text it had waits its turn: it was made after the copy of the
    /// last text and dated later, so the text before was offered as the newest version.
    func testTheLastTextOfANoteSavedAsItIsDeletedIsItsNewestCopy() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Lecture.md": "saved", "Other.md": ""])
        workspace.preferences.setEnabled(.fileRecovery, true)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        let lecture = try VaultPath("Lecture.md")
        await workspace.open(lecture)
        let note = try XCTUnwrap(workspace.markdownSession)
        // Copies asked for earlier and not made yet.
        for number in 0..<40 {
            let earlier = try VaultPath("Earlier \(number).md")
            workspace.workOnRecoveryCopies { _ = try? fileRecovery.takeSnapshot(of: "text", for: earlier, minimumInterval: 0) }
        }
        note.text = "saved and typed"
        try await note.save()

        await workspace.snapshotBeforeDeleting([lecture])

        XCTAssertEqual(try fileRecovery.snapshots(for: lecture).map { copy in try fileRecovery.text(of: copy) }, ["saved and typed", "saved"])
    }

    /// The notes are copied in groups, and an open one of the last group is saved while a note of an earlier one is downloaded.
    func testTheLastTextOfANoteSavedWhileOthersAreCopiedIsItsNewestCopy() async throws {
        let names = (0..<80).map { number in "Course/Lecture \(number).md" } + ["Course/Notes.md"]
        let (workspace, vault) = try await makeWorkspace(files: Dictionary(uniqueKeysWithValues: names.map { name in (name, "saved") }))
        workspace.preferences.setEnabled(.fileRecovery, true)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        let openNote = try VaultPath("Course/Notes.md")
        await workspace.open(openNote)
        let note = try XCTUnwrap(workspace.markdownSession)
        let isDownloading = Mutex(false), downloadMayEnd = DispatchSemaphore(value: 0)
        // The 45th by name, in the second group of 32; the open note is in the third.
        let nameInTheCloud = URL(fileURLWithPath: names[..<80].sorted()[44]).lastPathComponent
        workspace.store = VaultStore(root: vault, isOnlyInTheCloud: { location in location.lastPathComponent == nameInTheCloud }, readContents: { location in
            if location.lastPathComponent == nameInTheCloud {
                isDownloading.withLock { isDownloading in isDownloading = true }
                _ = downloadMayEnd.wait(timeout: .now() + 30) // Ended by the test; the time is for one that fails before.
            }
            return try Data(contentsOf: location)
        })

        let paths = try names.map(VaultPath.init)
        let copying = Task { await workspace.snapshotBeforeDeleting(paths) }
        try await waitUntil { isDownloading.withLock { isDownloading in isDownloading } }
        note.text = "saved and typed"
        try await note.save()
        downloadMayEnd.signal()
        _ = await copying.value
        await workspace.latestRecoveryWork?.value

        XCTAssertEqual(try fileRecovery.snapshots(for: openNote).map { copy in try fileRecovery.text(of: copy) }, ["saved and typed", "saved"])
        XCTAssertEqual(try fileRecovery.recoverableNotes().count, names.count)
    }

    /// The chosen notes are copied together before the first goes. Another app changes one of them before its turn.
    func testSeveralNotesDeletedForGoodEachHaveACopyOfTheirLastText() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "C.md": "c", "Folder/Inside.md": "inside", "Picture.png": "image"])
        workspace.preferences.setEnabled(.fileRecovery, true)
        workspace.vaultSettings.deletionMethod = .permanent
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        await workspace.open(try VaultPath("B.md"))
        try XCTUnwrap(workspace.markdownSession).text = "b and typed"
        let changedNote = vault.appendingPathComponent("C.md")
        let otherWindow = OpenWindow(name: { "Other" }, isRecording: { false }, saveOpenDocuments: {},
                                     keepUnsavedDocuments: { _ in true }, presentProblem: { _ in }, hasVaultOpen: { _ in false },
                                     openVaultIdentifier: { nil }, hasFileInTab: { _ in false }, follow: { _ in }, corePluginDidSwitch: { _, _ in },
                                     saveEdits: { _ in
                                         let isCopied = try fileRecovery.snapshots(for: try VaultPath("C.md")).isEmpty == false
                                         if isCopied, FileManager.default.fileExists(atPath: changedNote.path) { try Data("c, changed".utf8).write(to: changedNote) }
                                     })
        workspace.processServices.openWindows.add(otherWindow)

        await workspace.delete(try ["A.md", "B.md", "C.md", "Folder", "Picture.png"].map(VaultPath.init))

        withExtendedLifetime(otherWindow) {}
        await workspace.latestRecoveryWork?.value
        XCTAssertNil(workspace.errorMessage)
        for name in ["A.md", "B.md", "C.md", "Folder", "Picture.png"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(name).path), name)
        }
        let expectedCopies = ["A.md": ["a"], "B.md": ["b and typed", "b"], "C.md": ["c, changed", "c"], "Folder/Inside.md": ["inside"]]
        XCTAssertEqual(Set(try fileRecovery.recoverableNotes().map(\.path.rawValue)), Set(expectedCopies.keys))
        for (name, copies) in expectedCopies {
            XCTAssertEqual(try fileRecovery.snapshots(for: try VaultPath(name)).map { copy in try fileRecovery.text(of: copy) }, copies, name)
        }
    }

    func testTheNotesLeftWithoutACopyAreCounted() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Other.md": "text"])
        workspace.preferences.setEnabled(.fileRecovery, true)
        // Paths with no file: the count is what is checked, not the copies.
        let paths = try (0..<(WorkspaceModel.maximumNotesCopiedBeforeDeletion + 3)).map { number in try VaultPath("Gone/Note \(number).md") }
        let notesWithoutCopy = await workspace.snapshotBeforeDeleting(paths)
        XCTAssertEqual(notesWithoutCopy, 3)
    }

    // MARK: HUNT-102: a note grown past the limit

    func testANoteGrownPastTheLimitIsSavedAndSaysSo() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved"])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = String(repeating: "x", count: MarkdownSession.maximumEditableBytes + 1)
        try await note.save()
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: vault.appendingPathComponent("Lecture.md").path)[.size] as? Int, MarkdownSession.maximumEditableBytes + 1)
        XCTAssertTrue(note.errorMessage?.contains("8 MB") == true)
    }

    // MARK: Helpers

    private func makeVault(files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "SavedDataVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func makeWorkspace(files: [String: String]) async throws -> (WorkspaceModel, URL) {
        let vault = try makeVault(files: files)
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished }
        return (workspace, vault)
    }

    /// A rename, with "Update Links" chosen when Graphite asks.
    private func renameAnsweringUpdateLinks(_ path: VaultPath, to name: String, in workspace: WorkspaceModel) async {
        await workspace.rename(path, to: name)
        if let question = workspace.linkUpdateQuestions.current { await workspace.resolve(question, updatesLinks: true) }
    }

    private func coordinatedMove(from oldLocation: URL, to newLocation: URL) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var moveError: Error?
        coordinator.coordinate(writingItemAt: oldLocation, options: .forMoving, writingItemAt: newLocation, options: .forReplacing, error: &coordinationError) { coordinatedOld, coordinatedNew in
            do {
                coordinator.item(at: coordinatedOld, willMoveTo: coordinatedNew)
                try FileManager.default.moveItem(at: coordinatedOld, to: coordinatedNew)
                coordinator.item(at: coordinatedOld, didMoveTo: coordinatedNew)
            } catch { moveError = error }
        }
        if let coordinationError { throw coordinationError }
        if let moveError { throw moveError }
    }

    private func text(of relativePath: String, in vault: URL) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
