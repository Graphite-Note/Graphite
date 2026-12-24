/**
 * File: MacPDFNoteToolTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The Mac's Note tool through AppKit's mouse and key events on a PDF view: a click places a note and opens it
 *              to type, a click on a note opens it to edit, a drag moves it, its menu recolours and deletes it, Delete
 *              removes it, each one step undone and redone; a note's icon clicked with Text Selection opens it too.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
@testable import GraphiteUI
@testable import GraphiteApple
import GraphiteCore
import GraphiteTestSupport

@MainActor
final class MacPDFNoteToolTests: XCTestCase {
    override func setUp() async throws {
        // A note opens in a popover, which needs the application: a package test has none until it is asked for.
        _ = NSApplication.shared
    }

    private func notes(_ harness: MacPDFPageToolHarness) -> [PDFNote] {
        harness.page.annotations.compactMap(PDFNote.init(annotation:))
    }

    private func assertPlace(of note: PDFNote, is origin: CGPoint, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(note.iconBounds.minX, origin.x, accuracy: 0.01, message, file: file, line: line)
        XCTAssertEqual(note.iconBounds.minY, origin.y, accuracy: 0.01, message, file: file, line: line)
        XCTAssertEqual(note.iconBounds.size, PDFNote.iconSize, file: file, line: line)
    }

    private func editor(_ harness: MacPDFPageToolHarness) throws -> MacPDFNoteEditor {
        try XCTUnwrap(harness.interaction.openNoteEditor, "a note is open")
    }

    /// Types `text` in the open note, as its text view takes typing, and closes it, as one step.
    private func type(_ text: String, andCloseIn harness: MacPDFPageToolHarness) throws {
        let editor = try editor(harness)
        let textView = try XCTUnwrap(editor.textView)
        textView.insertText(text, replacementRange: NSRange(location: textView.string.utf16.count, length: 0))
        harness.step { editor.close() }
    }

    func testAClickPlacesANoteThatIsKeptWithWhatIsTypedAsOneStep() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        XCTAssertTrue(try editor(harness).isOpen, "The new note opens to type in.")
        XCTAssertTrue(notes(harness).isEmpty, "Nothing is placed before anything is typed.")
        try type("Check the units", andCloseIn: harness)

        let placed = try XCTUnwrap(notes(harness).first)
        XCTAssertEqual(placed.contents, "Check the units")
        assertPlace(of: placed, is: CGPoint(x: 100, y: 476), "Its icon's corner where the page was clicked.")
        XCTAssertEqual(harness.page.annotations.filter(PDFNote.isNote).count, 1)
        XCTAssertEqual(harness.session.undoManager.undoActionName, "Add Note")
        harness.session.undoManager.undo()
        XCTAssertTrue(harness.page.annotations.isEmpty, "Undo takes the note away.")
        harness.session.undoManager.redo()
        XCTAssertEqual(notes(harness).map(\.contents), ["Check the units"])
    }

    func testANoteLeftEmptyIsNotPlaced() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("  \n", andCloseIn: harness)
        XCTAssertTrue(harness.page.annotations.isEmpty)
        XCTAssertNotEqual(harness.session.undoManager.undoActionName, "Add Note", "No step places an empty note.")
    }

    func testAClickOnANoteOpensItToEditAndADragMovesIt() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First thought", andCloseIn: harness)

        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        XCTAssertEqual(try editor(harness).textView?.string, "First thought", "A click on the icon opens the note.")
        try type(", and a second", andCloseIn: harness)
        XCTAssertEqual(notes(harness).map(\.contents), ["First thought, and a second"])
        XCTAssertEqual(harness.session.undoManager.undoActionName, "Edit Note")

        try harness.drag(through: [CGPoint(x: 110, y: 490), CGPoint(x: 160, y: 440), CGPoint(x: 210, y: 390)])
        assertPlace(of: try XCTUnwrap(notes(harness).first), is: CGPoint(x: 200, y: 376), "Moved with the pointer.")
        XCTAssertEqual(harness.session.undoManager.undoActionName, "Move Note")
        XCTAssertNil(harness.interaction.openNoteEditor.flatMap { editor in editor.isOpen ? editor : nil }, "A drag does not open the note.")
        harness.session.undoManager.undo()
        assertPlace(of: try XCTUnwrap(notes(harness).first), is: CGPoint(x: 100, y: 476))
        harness.session.undoManager.undo()
        XCTAssertEqual(notes(harness).map(\.contents), ["First thought"])
    }

    /// The note was looked for on the page as it was before another device wrote there: it stayed where it was, without a word.
    func testANoteBeingDraggedWhenAnotherDevicesInkArrivesIsMoved() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("Moved meanwhile", andCloseIn: harness)
        let press = try harness.event(.leftMouseDown, at: CGPoint(x: 110, y: 490))
        let move = try harness.event(.leftMouseDragged, at: CGPoint(x: 210, y: 390))
        let release = try harness.event(.leftMouseUp, at: CGPoint(x: 210, y: 390))
        harness.tools?.mouseDown(press)
        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300, y: 100, width: 24, height: 24)),
                                    on: try XCTUnwrap(otherDevice.document.page(at: 0)))
        }
        harness.tools?.mouseDragged(move)
        harness.tools?.mouseUp(release)
        let page = try XCTUnwrap(harness.session.document.page(at: 0))
        let notesNow = page.annotations.compactMap(PDFNote.init(annotation:))
        let moved = try XCTUnwrap(notesNow.first { note in note.contents == "Moved meanwhile" })
        XCTAssertEqual(moved.iconBounds.minX, 200, accuracy: 0.5)
        XCTAssertEqual(moved.iconBounds.minY, 376, accuracy: 0.5)
        XCTAssertEqual(notesNow.count, 2, "The other device's note stays.")
    }

    func testTheMenuRecoloursAndDeletesANoteAndDeleteRemovesTheSelectedOne() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("Recolour me", andCloseIn: harness)

        let menu = try XCTUnwrap(harness.tools?.menu(for: try harness.event(.rightMouseDown, at: CGPoint(x: 110, y: 490))))
        XCTAssertEqual(menu.items.map { item in item.isSeparatorItem ? "-" : item.title },
                       ["Open Note", "-", "Yellow", "Green", "Blue", "Pink", "Purple", "Other Color…", "-", "Delete Note"])
        XCTAssertEqual(menu.items.first { item in item.title == "Yellow" }?.state, .on, "A new note is yellow.")
        let green = try XCTUnwrap(menu.items.first { item in item.title == "Green" })
        harness.step { menu.performActionForItem(at: menu.index(of: green)) }
        XCTAssertEqual(notes(harness).first?.color, PDFNote.colors[1].color)
        XCTAssertEqual(harness.session.undoManager.undoActionName, "Recolor Note")

        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        try editor(harness).close()
        var deleted = false
        try harness.step { deleted = try harness.pressDelete() }
        XCTAssertTrue(deleted)
        XCTAssertTrue(harness.page.annotations.isEmpty, "Delete removed the selected note.")
        XCTAssertEqual(harness.session.undoManager.undoActionName, "Delete Note")
        harness.session.undoManager.undo()
        XCTAssertEqual(notes(harness).map(\.contents), ["Recolour me"])
    }

    /// An edit and a colour put another annotation in the note's place, and Delete then did nothing (HUNT-913).
    func testANoteStaysSelectedWhenItsTextOrColourChanges() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First thought", andCloseIn: harness)
        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        try type(", and a second", andCloseIn: harness)
        let menu = try XCTUnwrap(harness.tools?.menu(for: try harness.event(.rightMouseDown, at: CGPoint(x: 110, y: 490))))
        harness.step { menu.performActionForItem(at: menu.indexOfItem(withTitle: "Green")) }
        XCTAssertEqual(notes(harness).map(\.contents), ["First thought, and a second"])

        var deleted = false
        try harness.step { deleted = try harness.pressDelete() }
        XCTAssertTrue(deleted, "The note is still the selected one.")
        XCTAssertTrue(harness.page.annotations.isEmpty)
        deleted = try harness.pressDelete()
        XCTAssertFalse(deleted, "Nothing is selected once it is gone.")
    }

    func testANoteClickedWithTextSelectionOpensAndItsMenuIsOffered() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        try harness.step {
            try harness.session.addNote(PDFNote(contents: "Made elsewhere", iconBounds: CGRect(x: 100, y: 476, width: 24, height: 24)), on: harness.page)
        }
        harness.choose(.textSelection)
        XCTAssertTrue(harness.interaction.handleMouseDown(try harness.event(.leftMouseDown, at: CGPoint(x: 110, y: 490))))
        XCTAssertEqual(try editor(harness).textView?.string, "Made elsewhere")
        let menu = harness.interaction.menu(for: try harness.event(.rightMouseDown, at: CGPoint(x: 110, y: 490)), defaultMenu: nil)
        XCTAssertEqual(menu?.items.last?.title, "Delete Note")
        XCTAssertFalse(harness.interaction.handleMouseDown(try harness.event(.leftMouseDown, at: CGPoint(x: 300, y: 100))), "Beside it PDFKit takes the click.")
    }

    /// Quit and Save knew nothing of the text in an open note, and it was lost (HUNT-490).
    func testASaveKeepsTheTextTypedSoFarInAnOpenNoteAndTypingGoesOn() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        let textView = try XCTUnwrap(try editor(harness).textView)
        textView.insertText("Check the", replacementRange: NSRange(location: 0, length: 0))
        harness.session.undoManager.groupsByEvent = true
        try await harness.session.save()
        let saved = try XCTUnwrap(PDFDocument(url: harness.location)?.page(at: 0))
        XCTAssertEqual(saved.annotations.compactMap(PDFNote.init(annotation:)).map(\.contents), ["Check the"])
        XCTAssertTrue(try editor(harness).isOpen, "Saving does not close the note.")

        textView.insertText(" units", replacementRange: NSRange(location: 9, length: 0))
        try editor(harness).close()
        XCTAssertEqual(notes(harness).map(\.contents), ["Check the units"], "One note, with what was typed since.")
    }

    /// The PDF is renamed, here or in another window, while a note on it is being written: the note stays open, what is typed
    /// after the rename is in the file at its new place, and nothing is left at the old one.
    func testTypingInAnOpenNoteGoesOnWhenThePDFIsRenamed() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        let textView = try XCTUnwrap(try editor(harness).textView)
        textView.insertText("Check the", replacementRange: NSRange(location: 0, length: 0))
        harness.session.undoManager.groupsByEvent = true

        // As `WorkspaceModel.completeMove` does: the saves wait, the file moves, the session follows and the saves go on.
        let heldSaves = SavesHeldDuringMove(sessions: [], pdfs: [harness.session], clock: ManualClock())
        let renamedLocation = harness.location.deletingLastPathComponent().appendingPathComponent("Answers.pdf")
        try FileManager.default.moveItem(at: harness.location, to: renamedLocation)
        let saving = Task { try await harness.session.save() }
        for _ in 0..<100 { await Task.yield() }
        textView.insertText(" units", replacementRange: NSRange(location: 9, length: 0))
        harness.session.followFile(to: renamedLocation)
        heldSaves.release()
        try await saving.value
        XCTAssertTrue(try editor(harness).isOpen, "The note stays open.")
        textView.insertText(" again", replacementRange: NSRange(location: 15, length: 0))
        try editor(harness).close()
        try await harness.session.save()

        let saved = try XCTUnwrap(PDFDocument(url: renamedLocation)?.page(at: 0))
        XCTAssertEqual(saved.annotations.compactMap(PDFNote.init(annotation:)).map(\.contents), ["Check the units again"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: renamedLocation.deletingLastPathComponent().path), ["Answers.pdf"])
    }

    /// A save that could not place the note took its text for kept, and closing the note did not try again (HUNT-490).
    func testTextASaveCouldNotKeepIsKeptWhenTheNoteCloses() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        let textView = try XCTUnwrap(try editor(harness).textView)
        textView.insertText("Check the units", replacementRange: NSRange(location: 0, length: 0))

        // The page is out of the document for a moment, so the note is refused once.
        let page = harness.page, document = harness.session.document
        document.removePage(at: 0)
        harness.step { harness.session.writePendingInkRecords() }
        XCTAssertNotNil(harness.session.errorMessage, "The refusal is reported.")
        XCTAssertTrue(notes(harness).isEmpty)
        document.insert(page, at: 0)

        harness.step { harness.interaction.openNoteEditor?.close() }
        XCTAssertEqual(notes(harness).map(\.contents), ["Check the units"])
    }

    /// Another device's ink on the page puts a new copy of it in the document (`PDFSession.takePagesChanged`), and what was
    /// typed in the open note from then on was lost when it closed.
    func testTextTypedAfterAnotherDeviceWroteOnThePageIsKept() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First", andCloseIn: harness)
        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        let textView = try XCTUnwrap(try editor(harness).textView)

        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300, y: 100, width: 24, height: 24)),
                                    on: try XCTUnwrap(otherDevice.document.page(at: 0)))
        }

        textView.insertText(" and second", replacementRange: NSRange(location: 5, length: 0))
        try editor(harness).close()
        XCTAssertEqual(try notesOnThePageNow(harness), ["Elsewhere", "First and second"], "One note, with what was typed since.")
        try await harness.session.save()
        let saved = try XCTUnwrap(PDFDocument(url: harness.location)?.page(at: 0))
        XCTAssertEqual(Set(saved.annotations.compactMap(PDFNote.init(annotation:)).map(\.contents)), ["Elsewhere", "First and second"])
    }

    /// A new note whose text was typed after the page was replaced was placed, but not selected as a new note is.
    func testANewNoteTypedAfterAnotherDeviceWroteOnThePageIsSelectedOncePlaced() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300, y: 100, width: 24, height: 24)),
                                    on: try XCTUnwrap(otherDevice.document.page(at: 0)))
        }
        try type("Here", andCloseIn: harness)
        XCTAssertEqual(try notesOnThePageNow(harness), ["Elsewhere", "Here"])
        XCTAssertTrue(try harness.pressDelete(), "The note just placed is the selected one.")
        XCTAssertEqual(try notesOnThePageNow(harness), ["Elsewhere"])
    }

    private func notesOnThePageNow(_ harness: MacPDFPageToolHarness) throws -> [String] {
        try XCTUnwrap(harness.session.document.page(at: 0)).annotations.compactMap(PDFNote.init(annotation:)).map(\.contents).sorted()
    }

    /// The open note went on showing its former text, and the next word typed wrote it over the other device's.
    func testAnOpenNoteShowsTheTextAnotherDeviceGaveIt() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First", andCloseIn: harness)
        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        let textView = try XCTUnwrap(try editor(harness).textView)

        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            let page = try XCTUnwrap(otherDevice.document.page(at: 0))
            let annotation = try XCTUnwrap(page.annotations.first(where: PDFNote.isNote))
            var note = try XCTUnwrap(PDFNote(annotation: annotation))
            note.contents = "First, from the iPad"
            try otherDevice.changeNote(annotation, on: page, to: note, actionName: "Edit Note")
        }
        XCTAssertEqual(textView.string, "First, from the iPad")

        textView.insertText(" and second", replacementRange: NSRange(location: textView.string.utf16.count, length: 0))
        try editor(harness).close()
        XCTAssertEqual(try notesOnThePageNow(harness), ["First, from the iPad and second"])
    }

    /// A note deleted on the other device comes back only with something new typed in it.
    func testANoteAnotherDeviceDeletedStaysDeletedUnlessTypedInSince() async throws {
        for typedSince in ["", " and second"] {
            let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
            harness.choose(.note)
            try harness.drag(through: [CGPoint(x: 100, y: 500)])
            try type("First", andCloseIn: harness)
            try harness.drag(through: [CGPoint(x: 110, y: 490)])
            let textView = try XCTUnwrap(try editor(harness).textView)
            try await harness.session.takeVersionOfAnotherDevice { otherDevice in
                let page = try XCTUnwrap(otherDevice.document.page(at: 0))
                try otherDevice.changeNote(try XCTUnwrap(page.annotations.first(where: PDFNote.isNote)), on: page, to: nil, actionName: "Delete Note")
            }
            if !typedSince.isEmpty { textView.insertText(typedSince, replacementRange: NSRange(location: 5, length: 0)) }
            try editor(harness).close()
            XCTAssertEqual(try notesOnThePageNow(harness), typedSince.isEmpty ? [] : ["First and second"])
        }
    }

    /// The colour panel stays open while the note is edited, and a colour chosen then brought back the old text (HUNT-495).
    func testAColourChosenLaterKeepsTheTextWrittenSinceTheMenuOpened() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First", andCloseIn: harness)
        let whenTheMenuOpened = try XCTUnwrap(harness.page.annotations.first(where: PDFNote.isNote))
        let name = try XCTUnwrap(notes(harness).first?.name)
        try harness.drag(through: [CGPoint(x: 110, y: 490)])
        try type(" and second", andCloseIn: harness)

        harness.step { MacPDFNoteMenu.recolor(whenTheMenuOpened, named: name, on: harness.page, to: PDFNote.colors[1].color, in: harness.session) }
        XCTAssertEqual(notes(harness).map(\.contents), ["First and second"])
        XCTAssertEqual(notes(harness).map(\.color), [PDFNote.colors[1].color])
    }

    /// A colour chosen in a panel left open did nothing once another device had written on the page (HUNT-875).
    func testAColourChosenAfterAnotherDeviceWroteOnThePageColoursTheNote() async throws {
        let harness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFNoteTool")
        harness.choose(.note)
        try harness.drag(through: [CGPoint(x: 100, y: 500)])
        try type("First", andCloseIn: harness)
        let whenTheMenuOpened = try XCTUnwrap(harness.page.annotations.first(where: PDFNote.isNote))
        let name = try XCTUnwrap(notes(harness).first?.name)
        func recolor() { MacPDFNoteMenu.recolor(whenTheMenuOpened, named: name, on: harness.page, to: PDFNote.colors[1].color, in: harness.session) }

        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            let page = try XCTUnwrap(otherDevice.document.page(at: 0))
            let annotation = try XCTUnwrap(page.annotations.first(where: PDFNote.isNote))
            var note = try XCTUnwrap(PDFNote(annotation: annotation))
            note.contents = "First, from the iPad"
            try otherDevice.changeNote(annotation, on: page, to: note, actionName: "Edit Note")
        }
        recolor()
        let recolored = try XCTUnwrap(harness.session.document.page(at: 0)).annotations.compactMap(PDFNote.init(annotation:))
        XCTAssertEqual(recolored.map(\.contents), ["First, from the iPad"])
        XCTAssertEqual(recolored.map(\.color), [PDFNote.colors[1].color])

        try await harness.session.takeVersionOfAnotherDevice { otherDevice in
            let page = try XCTUnwrap(otherDevice.document.page(at: 0))
            try otherDevice.changeNote(try XCTUnwrap(page.annotations.first(where: PDFNote.isNote)), on: page, to: nil, actionName: "Delete Note")
        }
        recolor()
        XCTAssertEqual(try notesOnThePageNow(harness), [], "A note deleted on the other device does not come back with a colour.")
        XCTAssertNil(harness.session.errorMessage)
    }
}
#endif
