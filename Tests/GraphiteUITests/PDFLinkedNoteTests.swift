/**
 * File: PDFLinkedNoteTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: New Linked Note from a PDF's page: the note made beside the PDF, the links both ways, and the page's link
 *              following a renamed note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
import GraphiteTestSupport
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class PDFLinkedNoteTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// A vault with a two-page notebook in a folder, open in a tab; its second page is turned a quarter.
    private func workspaceWithNotebook() async throws -> (workspace: WorkspaceModel, vault: URL, session: PDFSession) {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Plan.md": "# Plan\n"])
        let pageData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        for _ in 0..<2 {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: pageData as Data))
        try XCTUnwrap(document.page(at: 1)).rotation = 90
        try XCTUnwrap(document.dataRepresentation()).write(to: vault.appendingPathComponent("Course/Notebook.pdf"))
        let tabID = try await testBed.open("Course/Notebook.pdf", in: workspace)
        // Before that a rename is refused, as links to the item may be missed.
        try await waitUntil("the vault is read") { workspace.hasCompletedIndexScan }
        return (workspace, vault, try XCTUnwrap(workspace.document(for: tabID).pdfSession))
    }

    func testThePageAndItsNoteLinkToEachOther() async throws {
        let (workspace, vault, session) = try await workspaceWithNotebook()
        let made = await workspace.createLinkedNote(for: try VaultPath("Course/Notebook.pdf"), pageIndex: 1, in: session)
        XCTAssertNil(workspace.errorMessage)
        let note = try XCTUnwrap(made)
        XCTAssertEqual(note.rawValue, "Course/Notebook, p.2.md", "Beside the PDF, named as the page's link reads.")
        let text = try String(contentsOf: vault.appendingPathComponent(note.rawValue), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("[[") && text.contains("Notebook.pdf#page=2|Notebook, p.2]]") && text.hasSuffix("\n\n"), text)
        let noteTab = try XCTUnwrap(workspace.layout.tabID(showing: note))
        XCTAssertNotNil(workspace.layout.tabID(showing: try VaultPath("Course/Notebook.pdf")), "The PDF keeps its side.")
        XCTAssertEqual(workspace.document(for: noteTab).markdownSession?.selectionRequest?.location, (text as NSString).length, "The cursor goes under the link.")

        let page = try XCTUnwrap(session.document.page(at: 1))
        let box = try XCTUnwrap(session.textBoxes(on: page).first)
        XCTAssertEqual(box.plainText, "Notebook, p.2")
        XCTAssertTrue(page.bounds(for: .cropBox).contains(box.annotationBounds), "On the page: \(box.annotationBounds)")
        // The page is shown turned a quarter clockwise: its shown top left is the box's bottom left.
        XCTAssertLessThan(box.annotationBounds.minX, 60, "At the shown page's top: \(box.annotationBounds)")
        XCTAssertLessThan(box.annotationBounds.minY, 60, "At the shown page's left: \(box.annotationBounds)")
        XCTAssertEqual(session.undoManager.undoActionName, "Add Linked Note")
        try await session.save()
        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent("Course/Notebook.pdf"))?.page(at: 1))
        let address = try XCTUnwrap(saved.annotations.first { annotation in annotation.type == "Link" }?.url)
        XCTAssertTrue(address.absoluteString.hasPrefix("obsidian://open?vault="), "Obsidian's own address: \(address)")
        let link = try XCTUnwrap(SectionLink(openingURL: address))
        let linkedNote = await workspace.notePath(of: link)
        XCTAssertEqual(linkedNote, note, "The page's link leads to the note, whose name holds a dot.")

        session.undoManager.undo()
        XCTAssertTrue(session.textBoxes(on: page).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(note.rawValue).path), "The note stays.")
    }

    func testASecondNoteOfAPageGetsItsOwnNameAndPlace() async throws {
        let (workspace, _, session) = try await workspaceWithNotebook()
        let pdf = try VaultPath("Course/Notebook.pdf")
        let first = await workspace.createLinkedNote(for: pdf, pageIndex: 0, in: session)
        let second = await workspace.createLinkedNote(for: pdf, pageIndex: 0, in: session)
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, second)
        let boxes = session.textBoxes(on: try XCTUnwrap(session.document.page(at: 0)))
        XCTAssertEqual(boxes.count, 2)
        XCTAssertEqual(boxes.map(\.plainText), [first, second].compactMap { path in path?.stem })
        XCTAssertFalse(boxes[0].annotationBounds.intersects(boxes[1].annotationBounds), "One under the other: \(boxes.map(\.annotationBounds))")
    }

    /// The next vault was asked to open a note it does not have, or its own note of the same name.
    func testANoteMadeAsAnotherVaultOpensIsNotOpenedThere() async throws {
        let (workspace, vault, session) = try await workspaceWithNotebook()
        let nextVault = try testBed.makeVault(files: ["Welcome.md": "Welcome."])
        let pdf = try VaultPath("Course/Notebook.pdf")

        // Runs at once, up to its first wait for the first vault's files.
        let making = Task.immediate { @MainActor in await workspace.createLinkedNote(for: pdf, pageIndex: 0, in: session) }
        workspace.store = VaultStore(root: nextVault)
        let made = await making.value

        XCTAssertNil(made)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Notebook, p.1.md").path), "It is in the vault left.")
        XCTAssertNil(workspace.layout.tabID(showing: try VaultPath("Course/Notebook, p.1.md")))
    }

    /// Renamed within the second the PDF takes to save itself, the page kept a link to a note that was gone.
    func testANoteRenamedRightAwayKeepsItsLinkWhichUndoAndRedoWriteForItsNewName() async throws {
        let (workspace, vault, session) = try await workspaceWithNotebook()
        workspace.vaultSettings.updatesLinksAutomatically = true
        let made = await workspace.createLinkedNote(for: try VaultPath("Course/Notebook.pdf"), pageIndex: 0, in: session)
        await workspace.rename(try XCTUnwrap(made), to: "Entropy")
        XCTAssertNil(workspace.errorMessage)
        let page = try XCTUnwrap(session.document.page(at: 0))
        func linkOnThePage() -> [String] {
            session.textBoxes(on: page).map { box in
                box.plainText + " → " + (box.leadingAttributes.link.flatMap(SectionLink.init(openingURL:))?.note ?? "nothing")
            }
        }
        XCTAssertEqual(linkOnThePage(), ["Entropy → Course/Entropy"])

        session.undoManager.undo()
        XCTAssertEqual(linkOnThePage(), [])
        await workspace.rename(try VaultPath("Course/Entropy.md"), to: "Heat")
        session.undoManager.redo()
        XCTAssertEqual(linkOnThePage(), ["Heat → Course/Heat"], "Put back, the text links to the note as it is called now.")
        try await session.save()
        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent("Course/Notebook.pdf"))?.page(at: 0))
        XCTAssertEqual(PDFPageManager.textBoxes(on: saved).map(\.plainText), ["Heat"])
    }

    func testRenamingTheNoteRenamesAndRelinksItsTextOnThePage() async throws {
        let (workspace, vault, session) = try await workspaceWithNotebook()
        let pdf = try VaultPath("Course/Notebook.pdf")
        let made = await workspace.createLinkedNote(for: pdf, pageIndex: 0, in: session)
        let note = try XCTUnwrap(made)
        try await session.save()
        await workspace.closeTab(try XCTUnwrap(workspace.layout.tabID(showing: pdf)))
        await workspace.refreshIndexAndRecordChange(for: [pdf, note])
        let index = try XCTUnwrap(workspace.index)
        let backlinks = try await index.linkingNotes(to: note)
        XCTAssertEqual(backlinks, [pdf], "The note's backlinks show the PDF.")

        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.rename(note, to: "Entropy")
        XCTAssertNil(workspace.errorMessage)
        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent("Course/Notebook.pdf"))?.page(at: 0))
        let box = try XCTUnwrap(PDFPageManager.textBoxes(on: saved).first)
        XCTAssertEqual(box.plainText, "Entropy")
        XCTAssertEqual(box.leadingAttributes.link.flatMap(SectionLink.init(openingURL:))?.note, "Course/Entropy")
    }
}
