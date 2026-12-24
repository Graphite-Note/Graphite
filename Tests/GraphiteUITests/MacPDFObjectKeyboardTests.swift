/**
 * File: MacPDFObjectKeyboardTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The objects of a PDF page with the keyboard alone on the Mac: Tab chooses them in reading order across the
 *              page tools, the arrow keys move the chosen one in one step of the history, and Return opens it or places a
 *              new one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
import PDFKit
import PencilKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacPDFObjectKeyboardTests: XCTestCase {
    private var openedHarness: MacPDFPageToolHarness?
    private var clockSeconds: TimeInterval = 1_000_000

    override func setUp() async throws {
        try await super.setUp()
        // A note opens in a popover, which needs the application.
        _ = NSApplication.shared
        openedHarness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFObjectKeyboard") { [unowned self] in
            clockSeconds += 1
            return Date(timeIntervalSince1970: clockSeconds)
        }
    }

    private func makeFixture(tool: PDFMarkupTool) throws -> MacPDFPageToolHarness {
        let fixture = try XCTUnwrap(openedHarness)
        fixture.choose(tool)
        return fixture
    }

    private func assertRectangle(_ actual: CGRect?, _ expected: CGRect, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("Nothing is chosen. \(message)", file: file, line: line) }
        for (got, wanted) in [(actual.minX, expected.minX), (actual.minY, expected.minY), (actual.width, expected.width), (actual.height, expected.height)] {
            XCTAssertEqual(got, wanted, accuracy: 0.3, "\(actual) is not \(expected). \(message)", file: file, line: line)
        }
    }

    // MARK: Tab

    func testTabChoosesTheObjectsOfThePageFromTheTopDownAndTakesUpTheToolOfEach() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .pictures)
        for kind in MacPDFPageToolHarness.kindsFromTheTop {
            XCTAssertTrue(try fixture.pressTab())
            XCTAssertEqual(fixture.chosenObject?.kind, kind)
            XCTAssertEqual(fixture.tools?.tool, kind.tool)
            XCTAssertEqual(fixture.toolbar.chosenTool, kind.tool, "The row shows the tool of what is chosen.")
        }
        XCTAssertFalse(try fixture.pressTab(), "Past the last object Tab goes on to the window's next control.")
        XCTAssertNil(fixture.chosenObject, "Nothing stays chosen on a page the keyboard left.")
    }

    func testShiftTabChoosesThemFromTheBottomUp() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for kind in MacPDFPageToolHarness.kindsFromTheTop.reversed() {
            XCTAssertTrue(try fixture.pressTab(backward: true))
            XCTAssertEqual(fixture.chosenObject?.kind, kind)
        }
        XCTAssertFalse(try fixture.pressTab(backward: true))
    }

    func testTabGoesOnFromTheObjectAClickChose() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        fixture.tools?.mouseDown(try fixture.event(.leftMouseDown, at: CGPoint(x: 40, y: 390)))
        fixture.tools?.mouseUp(try fixture.event(.leftMouseUp, at: CGPoint(x: 40, y: 390)))
        XCTAssertEqual(fixture.chosenObject?.kind, .shape)
        XCTAssertTrue(try fixture.pressTab())
        XCTAssertEqual(fixture.chosenObject?.kind, .signature)
    }

    func testTabIsLeftToTheWindowWhereAClickChoosesNoObject() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for tool in [PDFMarkupTool.textSelection, .highlight, .draw, .eraseInk] {
            fixture.choose(tool)
            XCTAssertFalse(try fixture.pressTab(), "\(tool)")
            XCTAssertFalse(try fixture.pressReturn(), "\(tool)")
            XCTAssertFalse(try fixture.press(.right), "\(tool)")
            XCTAssertEqual(fixture.tools?.tool, tool)
        }
    }

    func testTabOnAPageWithoutObjectsGoesOn() throws {
        let fixture = try makeFixture(tool: .shapes)
        XCTAssertFalse(try fixture.pressTab())
        XCTAssertFalse(try fixture.pressTab(backward: true))
    }

    /// The boxes of another application may have no names and lie in one place, where only the upper one can be chosen.
    func testTabDoesNotStayAmongBoxesWithoutNamesInOnePlace() throws {
        let fixture = try makeFixture(tool: .textBox)
        for text in ["Lower", "Upper"] {
            let annotation = PDFAnnotation(bounds: CGRect(x: 100, y: 400, width: 150, height: 30), forType: .freeText, withProperties: nil)
            annotation.contents = text
            fixture.page.addAnnotation(annotation)
        }
        XCTAssertTrue(try fixture.pressTab())
        XCTAssertEqual(fixture.chosenObject?.spokenName, "Upper")
        XCTAssertFalse(try fixture.pressTab())
    }

    func testDeleteRemovesAndEscapeLeavesWhatTabChose() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for _ in 0..<3 { XCTAssertTrue(try fixture.pressTab()) }
        XCTAssertEqual(fixture.chosenObject?.kind, .shape)
        XCTAssertTrue(try fixture.pressEscape())
        XCTAssertNil(fixture.chosenObject)
        XCTAssertFalse(try fixture.press(.right), "With nothing chosen the arrow keys scroll the PDF.")

        for _ in 0..<3 { XCTAssertTrue(try fixture.pressTab()) }
        try fixture.step { XCTAssertTrue(try fixture.pressDelete()) }
        XCTAssertFalse(fixture.page.annotations.contains(where: PDFShape.isShape))
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Delete Shape")
    }

    // MARK: Arrow keys

    func testArrowKeysMoveEachKindByAPointOrTenAsOneStepOfTheHistory() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for kind in MacPDFPageToolHarness.kindsFromTheTop {
            XCTAssertTrue(try fixture.pressTab())
            let before = try XCTUnwrap(fixture.chosenObject).bounds
            try fixture.step { XCTAssertTrue(try fixture.press(.right)) }
            assertRectangle(fixture.chosenObject?.bounds, before.offsetBy(dx: 1, dy: 0), "\(kind)")
            // Outside an undo group: a press that registered a step of its own would raise here.
            XCTAssertTrue(try fixture.press(.right))
            XCTAssertTrue(try fixture.press(.down, modifiers: .shift))
            let after = before.offsetBy(dx: 2, dy: -10)
            assertRectangle(fixture.chosenObject?.bounds, after, "\(kind)")

            fixture.session.undoManager.undo()
            assertRectangle(fixture.chosenObject?.bounds, before, "One Undo takes back the whole run: \(kind).")
            fixture.session.undoManager.redo()
            assertRectangle(fixture.chosenObject?.bounds, after, "Redo makes the whole run again: \(kind).")
        }
    }

    func testAMoveAfterAClickIsAStepOfItsOwn() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for _ in 0..<3 { XCTAssertTrue(try fixture.pressTab()) }
        let before = try XCTUnwrap(fixture.chosenObject).bounds
        try fixture.step { XCTAssertTrue(try fixture.press(.right)) }
        fixture.tools?.mouseDown(try fixture.event(.leftMouseDown, at: CGPoint(x: 41, y: 390)))
        fixture.tools?.mouseUp(try fixture.event(.leftMouseUp, at: CGPoint(x: 41, y: 390)))
        try fixture.step { XCTAssertTrue(try fixture.press(.right)) }
        fixture.session.undoManager.undo()
        assertRectangle(fixture.chosenObject?.bounds, before.offsetBy(dx: 1, dy: 0))
        fixture.session.undoManager.undo()
        assertRectangle(fixture.chosenObject?.bounds, before)
    }

    func testAMoveAfterAnUndoIsAStepOfItsOwn() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        for _ in 0..<3 { XCTAssertTrue(try fixture.pressTab()) }
        let before = try XCTUnwrap(fixture.chosenObject).bounds
        try fixture.step { XCTAssertTrue(try fixture.press(.right)) }
        fixture.session.undoManager.undo()
        try fixture.step { XCTAssertTrue(try fixture.press(.left)) }
        assertRectangle(fixture.chosenObject?.bounds, before.offsetBy(dx: -1, dy: 0))
        fixture.session.undoManager.undo()
        assertRectangle(fixture.chosenObject?.bounds, before)
    }

    /// Another application's objects may have no names: the first move gives one, by which the later ones find them.
    func testAnotherApplicationsShapeAndNoteWithoutNamesAreMovedAsOneStep() throws {
        let fixture = try makeFixture(tool: .shapes)
        let square = PDFAnnotation(bounds: CGRect(x: 100, y: 400, width: 80, height: 40), forType: .square, withProperties: nil)
        let note = PDFAnnotation(bounds: CGRect(x: 100, y: 200, width: 24, height: 24), forType: .text, withProperties: nil)
        note.contents = "Check"
        for annotation in [square, note] { fixture.page.addAnnotation(annotation) }
        for expectedKind in [MacPDFPageObject.Kind.shape, .note] {
            XCTAssertTrue(try fixture.pressTab())
            XCTAssertEqual(fixture.chosenObject?.kind, expectedKind)
            let before = try XCTUnwrap(fixture.chosenObject).bounds
            try fixture.step { XCTAssertTrue(try fixture.press(.up)) }
            XCTAssertTrue(try fixture.press(.up))
            assertRectangle(fixture.chosenObject?.bounds, before.offsetBy(dx: 0, dy: 2))
            fixture.session.undoManager.undo()
            XCTAssertEqual(try XCTUnwrap(fixture.page.annotations.first { annotation in MacPDFPageObject.Kind(of: annotation) == expectedKind }).bounds.minY,
                           before.minY, accuracy: 0.3)
            fixture.session.undoManager.redo()
            XCTAssertEqual(try XCTUnwrap(fixture.page.annotations.first { annotation in MacPDFPageObject.Kind(of: annotation) == expectedKind }).bounds.minY,
                           before.minY + 2, accuracy: 0.3)
        }
    }

    func testArrowKeysWithCommandOrOptionAreLeftToThePDFView() async throws {
        let fixture = try makeFixture(tool: .shapes)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        XCTAssertTrue(try fixture.pressTab())
        let before = try XCTUnwrap(fixture.chosenObject).bounds
        XCTAssertFalse(try fixture.press(.down, modifiers: .command))
        XCTAssertFalse(try fixture.press(.down, modifiers: .option))
        assertRectangle(fixture.chosenObject?.bounds, before)
    }

    // MARK: Return

    func testReturnPlacesTheRowsShapeInTheMiddleOfThePageAndTheArrowsMoveIt() throws {
        let fixture = try makeFixture(tool: .shapes)
        try fixture.step { XCTAssertTrue(try fixture.pressReturn()) }
        let placed = try XCTUnwrap(fixture.page.annotations.first.flatMap(PDFShape.init(annotation:)))
        assertRectangle(placed.boxRectangle, CGRect(x: 140, y: 260, width: 120, height: 80))
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Add Rectangle")
        XCTAssertEqual(fixture.tools?.shapes?.selectedShapeName, placed.name, "The new shape is chosen.")
        XCTAssertTrue(try fixture.pressReturn(), "Return on a chosen shape is taken, and places no second one.")
        XCTAssertEqual(fixture.page.annotations.count, 1)
        try fixture.step { XCTAssertTrue(try fixture.press(.left, modifiers: .shift)) }
        assertRectangle(fixture.page.annotations.first.flatMap(PDFShape.init(annotation:))?.boxRectangle, CGRect(x: 130, y: 260, width: 120, height: 80))
    }

    func testReturnPlacesATextBoxToTypeInWhichEscapeLeavesChosen() throws {
        let fixture = try makeFixture(tool: .textBox)
        XCTAssertTrue(try fixture.pressReturn())
        XCTAssertEqual(fixture.tools?.textObjectTool?.isTyping, true)
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView, "The new box is typed in at once.")
        textView.insertText("Bandwidth", replacementRange: textView.selectedRange())
        // Keys that reach the PDF view all the same belong to the text.
        XCTAssertFalse(try fixture.press(.right))
        XCTAssertFalse(try fixture.pressTab())
        XCTAssertFalse(try fixture.pressReturn())
        XCTAssertTrue(fixture.session.textBoxes(on: fixture.page).isEmpty, "None of them placed or moved anything.")

        fixture.step { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }
        let placed = try XCTUnwrap(fixture.session.textBoxes(on: fixture.page).first)
        XCTAssertEqual(placed.plainText, "Bandwidth")
        XCTAssertEqual(placed.middle.x, 200, accuracy: 2)
        XCTAssertEqual(placed.middle.y, 300, accuracy: 2)
        XCTAssertEqual(fixture.chosenObject?.spokenName, "Bandwidth")
        XCTAssertTrue(fixture.window.firstResponder === fixture.view, "The arrow keys reach the PDF again.")
        try fixture.step { XCTAssertTrue(try fixture.press(.up)) }
        XCTAssertEqual(try XCTUnwrap(fixture.session.textBoxes(on: fixture.page).first).middle.y, placed.middle.y + 1, accuracy: 0.1)

        XCTAssertTrue(try fixture.pressReturn(), "Return opens the chosen box to type in.")
        XCTAssertEqual((fixture.window.firstResponder as? NSTextView)?.string, "Bandwidth")
    }

    func testReturnPlacesANoteWhichEscapeClosesAndLeavesChosen() throws {
        let fixture = try makeFixture(tool: .note)
        XCTAssertTrue(try fixture.pressReturn())
        let editor = try XCTUnwrap(fixture.interaction.openNoteEditor)
        XCTAssertTrue(editor.isOpen)
        let textView = try XCTUnwrap(editor.textView)
        textView.insertText("Check the units", replacementRange: textView.selectedRange())
        XCTAssertFalse(try fixture.press(.right), "While the note is typed in, the arrow keys are its own.")
        fixture.step { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

        XCTAssertNil(editor.textView, "Escape closes the note.")
        let placed = try XCTUnwrap(fixture.page.annotations.first.flatMap(PDFNote.init(annotation:)))
        XCTAssertEqual(placed.contents, "Check the units")
        XCTAssertEqual(placed.iconBounds.midX, 200, accuracy: 0.5)
        XCTAssertEqual(placed.iconBounds.midY, 300, accuracy: 0.5)
        XCTAssertEqual(fixture.chosenObject?.spokenName, "Check the units")
        fixture.tools?.notes?.openChosenObject()
        XCTAssertEqual(editor.textView?.string, "Check the units")
    }

    func testReturnOpensTheRowsPanelForAPictureAndItsSheetForTheFirstSignature() throws {
        let fixture = try makeFixture(tool: .pictures)
        XCTAssertTrue(try fixture.pressReturn())
        XCTAssertTrue(fixture.toolbar.isChoosingPicture)
        fixture.choose(.sign)
        XCTAssertTrue(try fixture.pressReturn())
        XCTAssertTrue(fixture.toolbar.isCreatingSignature, "With no signature kept, one is drawn first.")
    }

    func testReturnPlacesTheSignatureDrawnLast() throws {
        let fixture = try makeFixture(tool: .sign)
        let store = PDFSignatureStore(directory: try TemporaryVault.make(prefix: "MacPDFObjectKeyboardSignatures", for: self).root)
        _ = try store.save(try MacPDFPageToolHarness.signature(strokeCount: 1), madeAt: Date(timeIntervalSince1970: 100))
        _ = try store.save(try MacPDFPageToolHarness.signature(strokeCount: 3), madeAt: Date(timeIntervalSince1970: 200))
        fixture.interaction.savedSignatures = PDFSignatureStore(directory: store.directory)
        try fixture.step { XCTAssertTrue(try fixture.pressReturn()) }
        XCTAssertEqual(try PDFSession.editableInk(on: fixture.page).drawing.strokes.count, 3)
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Add Signature")
        XCTAssertFalse(fixture.toolbar.isCreatingSignature)
        XCTAssertEqual(fixture.chosenObject?.kind, .signature)
        XCTAssertEqual(try XCTUnwrap(fixture.chosenObject).bounds.midX, 200, accuracy: 3)
    }
}
#endif
