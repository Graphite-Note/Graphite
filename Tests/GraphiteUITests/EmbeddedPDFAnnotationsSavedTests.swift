/**
 * File: EmbeddedPDFAnnotationsSavedTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Annotations just made on a PDF shown in a note are in its file before the PDF moves, the window closes or
 *              Graphite quits.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// An embed saves itself up to 30 seconds after a stroke or a highlight. A PDF renamed, or a window closed, before that lost
/// them: only the PDFs of tabs were saved.
@MainActor
final class EmbeddedPDFAnnotationsSavedTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let slides = "Course/Slides.pdf"

    override func tearDown() async throws { testBed.tearDown() }

    /// A window with an open note that shows the PDF, and a highlight made there a moment ago.
    private func windowWithHighlightJustMadeInANote() async throws -> (workspace: WorkspaceModel, vault: URL, embed: PDFSession, highlight: PDFMarkup) {
        let vault = try testBed.makeVault(files: ["Note.md": "Text\n", "Course/Week.md": "Week\n"])
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1).write(to: vault.appendingPathComponent(slides))
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        try await testBed.open("Note.md", in: workspace)
        let embed = try await workspace.embeddedPDFSessions.openSession(at: vault.appendingPathComponent(slides))
        workspace.embeddedPDFSessions.add(embed)
        let highlight = PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])
        try embed.apply(.addMarkup(page: 0, markup: highlight))
        XCTAssertTrue(embed.hasUnsavedChanges)
        return (workspace, vault, embed, highlight)
    }

    private func holds(_ highlight: PDFMarkup, in path: String, of vault: URL) -> Bool {
        PDFDocument(url: vault.appendingPathComponent(path))?.page(at: 0)?.annotations.contains { annotation in
            annotation.persistentName == highlight.name
        } == true
    }

    private func pdfNames(inFolder folder: String, of vault: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent(folder).path).filter { name in name.hasSuffix(".pdf") }.sorted()
    }

    func testARenamedPDFKeepsTheHighlightJustMadeInANote() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        await workspace.rename(try VaultPath(slides), to: "Lecture")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(holds(highlight, in: "Course/Lecture.pdf", of: vault))
        XCTAssertFalse(embed.hasUnsavedChanges)
        XCTAssertEqual(try pdfNames(inFolder: "Course", of: vault), ["Lecture.pdf"])
    }

    func testTheFolderOfAPDFRenamedKeepsTheHighlightJustMadeInANote() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        await workspace.rename(try VaultPath("Course"), to: "Archive")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(holds(highlight, in: "Archive/Slides.pdf", of: vault))
        withExtendedLifetime(embed) {}
    }

    /// The file is gone from its old place before anything could be saved, so a copy beside it holds the highlight, once.
    func testAPDFMovedByAnotherAppLeavesTheHighlightInACopy() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        let oldLocation = vault.appendingPathComponent(slides), newLocation = vault.appendingPathComponent("Course/Lecture.pdf")
        try FileManager.default.moveItem(at: oldLocation, to: newLocation)
        await workspace.followExternalMove(from: oldLocation, to: newLocation)

        let copies = try pdfNames(inFolder: "Course", of: vault).filter { name in name != "Lecture.pdf" }
        XCTAssertEqual(copies.count, 1)
        let copy = try XCTUnwrap(copies.first)
        XCTAssertTrue(holds(highlight, in: "Course/" + copy, of: vault))
        XCTAssertFalse(embed.hasUnsavedChanges, "Nothing is left to save at the old place.")
        try embed.apply(.rotate(page: 0, clockwise: true))
        XCTAssertTrue(embed.hasUnsavedChanges, "What is done after the copy is not in it.")
    }

    /// Share… of the file list gave the system the file as it was before the last strokes.
    func testAPDFSharedFromTheFileListHasTheHighlightJustMadeInANote() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        await workspace.shareFiles(at: [try VaultPath(slides)])
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.fileShareRequest?.locations.map(\.lastPathComponent), ["Slides.pdf"])
        XCTAssertTrue(holds(highlight, in: slides, of: vault))
        XCTAssertFalse(embed.hasUnsavedChanges)
    }

    func testAPDFThatCannotBeSavedIsNotSharedWithoutAWord() async throws {
        let (workspace, vault, embed, _) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))
        await workspace.shareFiles(at: [try VaultPath(slides)])
        XCTAssertNil(workspace.fileShareRequest)
        XCTAssertEqual(workspace.errorMessage, "The annotations on “Slides.pdf” could not be saved.")
        XCTAssertTrue(embed.hasUnsavedChanges)
    }

    /// A drag out of the Mac's file tree, and ⌘C there, give the Finder the item itself.
    func testAFolderLeavingGraphiteHasTheHighlightJustMadeOnAPDFInIt() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        await workspace.saveEditsBeforeLeaving(of: [try VaultPath("Course")])
        XCTAssertTrue(holds(highlight, in: slides, of: vault))
        withExtendedLifetime(embed) {}
    }

    /// The first file's conflict left the files after it without their edits, and they went all the same.
    func testAFileThatCannotBeSavedDoesNotKeepTheOthersLeavingWithItFromBeingSaved() async throws {
        let (workspace, vault, embed, _) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))
        try XCTUnwrap(workspace.markdownSession).text = "Text just typed\n"

        await workspace.saveEditsBeforeLeaving(of: [try VaultPath(slides), try VaultPath("Note.md")])

        XCTAssertEqual(workspace.errorMessage, "The annotations on “Slides.pdf” could not be saved.")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Note.md"), encoding: .utf8), "Text just typed\n")
        withExtendedLifetime(embed) {}
    }

    #if os(macOS)
    /// A message over the window as the drag began stood in the way of the note or folder it was on its way to.
    func testAFailedSaveOfFilesDraggedInTheMacsTreeIsToldOnceAnotherAppHasThem() async throws {
        let (workspace, vault, embed, _) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))
        let fileTree = FileTreeController(workspace: workspace)

        fileTree.saveDraggedItems([try VaultPath(slides)])
        try await waitUntil("the save to be refused") { embed.hasExternalConflict }
        await fileTree.draggedItemsWereLetGo(isTakenByAnotherApp: false)
        XCTAssertNil(workspace.errorMessage)

        fileTree.saveDraggedItems([try VaultPath(slides)])
        await fileTree.draggedItemsWereLetGo(isTakenByAnotherApp: true)
        XCTAssertEqual(workspace.errorMessage, "The annotations on “Slides.pdf” could not be saved.")
    }
    #endif

    func testQuittingSavesTheHighlightJustMadeInANote() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        try await workspace.openWindow.saveOpenDocuments()
        XCTAssertTrue(holds(highlight, in: slides, of: vault))
        XCTAssertFalse(embed.hasUnsavedChanges)
    }

    /// Another app saved the PDF meanwhile, so the highlight cannot go into it.
    func testQuittingWithAHighlightThatConflictsLeavesItInACopy() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))

        do { try await workspace.openWindow.saveOpenDocuments(); XCTFail("The file changed meanwhile.") } catch {}
        let isSafe = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: true)

        XCTAssertTrue(isSafe)
        let copy = try XCTUnwrap(try pdfNames(inFolder: "Course", of: vault).first { name in name != "Slides.pdf" })
        XCTAssertTrue(holds(highlight, in: "Course/" + copy, of: vault))
        XCTAssertEqual(PDFDocument(url: vault.appendingPathComponent(slides))?.pageCount, 3)
        withExtendedLifetime(embed) {}
    }

    func testClosingTheWindowSavesTheHighlightJustMadeInANote() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        let outcome = await workspace.saveBeforeWindowCloses()
        XCTAssertEqual(outcome.copied, [])
        XCTAssertEqual(outcome.notCopied, [])
        XCTAssertTrue(holds(highlight, in: slides, of: vault))
        withExtendedLifetime(embed) {}
    }

    /// Close Window saves the window, and the window saves itself once more as it goes: one copy, not two.
    func testCloseWindowWithAHighlightThatConflictsWritesOneCopy() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))

        let mayClose = await workspace.saveBeforeClosingWindow()
        let outcome = await workspace.saveBeforeWindowCloses()

        XCTAssertTrue(mayClose)
        let copies = try pdfNames(inFolder: "Course", of: vault).filter { name in name != "Slides.pdf" }
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(outcome.copied, copies)
        XCTAssertTrue(holds(highlight, in: "Course/" + (try XCTUnwrap(copies.first)), of: vault))
        try embed.apply(.rotate(page: 0, clockwise: true))
        _ = await workspace.saveBeforeWindowCloses()
        XCTAssertEqual(try pdfNames(inFolder: "Course", of: vault).count, 3, "What came after the copy is in one of its own.")
    }

    /// The folder of the vault left cannot be written any more once the next one is open, so quitting could not copy them.
    func testOpeningAnotherVaultLeavesAHighlightThatConflictsInACopy() async throws {
        let (workspace, vault, embed, highlight) = try await windowWithHighlightJustMadeInANote()
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent(slides))

        try await workspace.openFolderAsVault(try testBed.makeVault(files: ["Other.md": "Text\n"]))

        let copy = try XCTUnwrap(try pdfNames(inFolder: "Course", of: vault).first { name in name != "Slides.pdf" })
        XCTAssertTrue(holds(highlight, in: "Course/" + copy, of: vault))
        XCTAssertFalse(embed.hasUnsavedChanges, "Nothing of the vault left holds quitting up.")
        XCTAssertTrue(workspace.errorMessage?.contains(copy) == true)
        try await workspace.openWindow.saveOpenDocuments()
    }

    /// The copy goes into the vault at its new place, and the old folder does not come back.
    func testAVaultFolderRenamedAsAHighlightIsMadeKeepsItInACopy() async throws {
        let parentFolder = try testBed.makeVault(files: [:])
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true)
        let renamedFolder = parentFolder.appendingPathComponent("Renamed", isDirectory: true)
        let location = folder.appendingPathComponent("Slides.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1).write(to: location)
        let embed = try await workspace.embeddedPDFSessions.openSession(at: location)
        workspace.embeddedPDFSessions.add(embed)
        let highlight = PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])
        try embed.apply(.addMarkup(page: 0, markup: highlight))
        try FileManager.default.moveItem(at: folder, to: renamedFolder)

        await workspace.vaultFolderDidMove(to: renamedFolder)

        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, "Renamed")
        let copy = try XCTUnwrap(try pdfNames(inFolder: "Renamed", of: parentFolder).first { name in name != "Slides.pdf" })
        XCTAssertTrue(holds(highlight, in: "Renamed/" + copy, of: parentFolder))
        XCTAssertFalse(embed.hasUnsavedChanges)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }
}
