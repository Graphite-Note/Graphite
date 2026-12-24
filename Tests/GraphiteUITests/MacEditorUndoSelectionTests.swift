/**
 * File: MacEditorUndoSelectionTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Undo and Redo of the Mac editor's commands put the cursor and the view back, those of typing go to it, and
 *              bold marks every piece of a selection.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class MacEditorUndoSelectionTests: XCTestCase {
    /// Lets the run loop close the step of Undo the last edit opened.
    private func endTheEvent() async {
        let turnPassed = expectation(description: "next turn")
        DispatchQueue.main.async { turnPassed.fulfill() }
        await fulfillment(of: [turnPassed], timeout: 5)
    }

    private func type(_ text: String, in fixture: MacMarkdownEditorFixture) {
        fixture.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func testReturnInANumberedListIsTakenBackWithTheCursorInItsItem() async throws {
        let list = (1...60).map { number in "\(number). item \(number)" }.joined(separator: "\n")
        let fixture = try await MacMarkdownEditorFixture(text: list)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        let itemEnd = NSMaxRange((list as NSString).range(of: "3. item 3"))
        fixture.textView.setSelectedRange(NSRange(location: itemEnd, length: 0))
        await endTheEvent()
        type("\n", in: fixture)
        await endTheEvent()
        let newItem = NSRange(location: itemEnd + 4, length: 0)
        XCTAssertEqual(fixture.textView.selectedRange(), newItem)
        XCTAssertTrue(fixture.textView.string.hasSuffix("61. item 60"))
        let viewTop = fixture.textView.visibleRect.minY

        for _ in 0..<2 {
            fixture.coordinator.noteUndoManager.undo()
            XCTAssertEqual(fixture.textView.string, list)
            XCTAssertEqual(fixture.textView.selectedRange(), NSRange(location: itemEnd, length: 0), "Not the end of the renumbered items.")
            XCTAssertEqual(fixture.textView.visibleRect.minY, viewTop, accuracy: 1, "The view stays.")
            fixture.coordinator.noteUndoManager.redo()
            XCTAssertEqual(fixture.textView.selectedRange(), newItem)
        }
    }

    func testAFootnoteTakenBackLeavesTheCursorAtItsReference() async throws {
        let text = "A claim.\n\n" + (1...80).map { number in "Line \(number)" }.joined(separator: "\n\n") + "\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.coordinator.resume(fixture.scrollView)
        let reference = NSRange(location: 7, length: 0)
        fixture.textView.setSelectedRange(reference)
        // As the Insert menu asks for it.
        fixture.session.apply(MarkdownEditing.insertingFootnote(in: text as NSString, selection: reference))
        XCTAssertTrue(fixture.coordinator.applyPendingInsertions(to: fixture.textView))
        await endTheEvent()
        let end = (fixture.textView.string as NSString).length
        XCTAssertEqual(fixture.textView.selectedRange().location, end)

        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(fixture.textView.string, text)
        XCTAssertEqual(fixture.textView.selectedRange(), reference)
        fixture.coordinator.noteUndoManager.redo()
        XCTAssertEqual(fixture.textView.selectedRange().location, end)
    }

    func testBoldTakenBackSelectsTheSameWordsAndTypingGoesOnAsAStepOfItsOwn() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "one two three")
        defer { fixture.tearDown() }
        let textView = fixture.textView, undoManager = fixture.coordinator.noteUndoManager
        textView.setSelectedRange(NSRange(location: 4, length: 3))
        await endTheEvent()
        XCTAssertTrue(fixture.coordinator.runKeyCommand(.bold, in: textView))
        await endTheEvent()
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 6, length: 3))
        textView.setSelectedRange(NSRange(location: 11, length: 0))
        type("!", in: fixture)
        await endTheEvent()
        XCTAssertEqual(textView.string, "one **two**! three")

        undoManager.undo()
        XCTAssertEqual(textView.string, "one **two** three")
        undoManager.undo()
        XCTAssertEqual(textView.string, "one two three")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 3))
        XCTAssertFalse(undoManager.canUndo)
        undoManager.redo()
        XCTAssertEqual(textView.string, "one **two** three")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 6, length: 3))
    }

    func testATickedTaskIsTakenBackWithoutMovingTheCursor() async throws {
        let text = "- [ ] task\n\nWriting here"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let cursor = NSRange(location: (text as NSString).length, length: 0)
        fixture.textView.setSelectedRange(cursor)
        await endTheEvent()
        XCTAssertTrue(fixture.coordinator.toggleTask(atCharacter: 3, in: fixture.textView))
        await endTheEvent()
        XCTAssertEqual(fixture.textView.string, "- [x] task\n\nWriting here")
        XCTAssertEqual(fixture.textView.selectedRange(), cursor)
        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(fixture.textView.string, text)
        XCTAssertEqual(fixture.textView.selectedRange(), cursor)
    }

    /// AppKit leaves the cursor where the person clicked since: the text changed out of sight, and nothing seemed to happen.
    func testUndoAndRedoOfTypingGoToItWhenTheCursorHasLeftIt() async throws {
        let text = "one two\n" + String(repeating: "\nline", count: 120)
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView, undoManager = fixture.coordinator.noteUndoManager
        fixture.window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        await endTheEvent()
        type("x", in: fixture)
        await endTheEvent()
        func leave() {
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
            XCTAssertGreaterThan(textView.visibleRect.minY, 400)
        }
        leave()
        undoManager.undo()
        await endTheEvent()
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 3, length: 0))
        XCTAssertLessThan(textView.visibleRect.minY, 40, "The line the letter was taken from shows.")
        leave()
        undoManager.redo()
        await endTheEvent()
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertLessThan(textView.visibleRect.minY, 40)
    }

    /// In a long note, which is styled piece by piece, the text storage reports an Undo as an edit of the whole paragraph:
    /// the cursor went to the paragraph's end.
    func testUndoInALongNoteGoesToTheWordsTakenBackAndNotToTheParagraphsEnd() async throws {
        let text = (1...3_000).map { number in "Paragraph \(number) with some words that go on for a while and wrap in a narrow window" }.joined(separator: "\n\n")
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView, undoManager = fixture.coordinator.noteUndoManager
        fixture.window.makeFirstResponder(textView)
        for number in [2_990, 1_500] {
            let place = NSRange(location: NSMaxRange((text as NSString).range(of: "Paragraph \(number) ")), length: 0)
            textView.setSelectedRange(place)
            textView.scrollRangeToVisible(place)
            await endTheEvent()
            type("new ", in: fixture)
            await endTheEvent()
            textView.setSelectedRange(NSRange(location: 5, length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
            await endTheEvent()
            undoManager.undo()
            await endTheEvent()
            XCTAssertEqual(textView.string, text)
            XCTAssertEqual(textView.selectedRange(), place)
            textView.setSelectedRange(NSRange(location: 5, length: 0))
            undoManager.redo()
            await endTheEvent()
            XCTAssertEqual(textView.selectedRange(), NSRange(location: place.location + 4, length: 0))
            undoManager.undo()
            await endTheEvent()
        }
    }

    /// The text put back in a folded section stayed out of sight.
    func testUndoInAFoldedSectionOpensIt() async throws {
        let text = "# One\n\nalpha\n\n# Two\n\nbeta\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView
        fixture.window.makeFirstResponder(textView)
        let place = NSRange(location: NSMaxRange((text as NSString).range(of: "alpha")), length: 0)
        textView.setSelectedRange(place)
        await endTheEvent()
        type(" more", in: fixture)
        await endTheEvent()
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        fixture.coordinator.foldTracking.scanIfWaiting()
        fixture.coordinator.foldButtons.toggle(try XCTUnwrap(fixture.coordinator.foldTracking.regions.first).key)
        XCTAssertEqual(fixture.session.foldedKeys.count, 1)
        fixture.coordinator.noteUndoManager.undo()
        await endTheEvent()
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(fixture.session.foldedKeys, [])
        XCTAssertEqual(textView.selectedRange(), place)
    }

    /// AppKit makes Undo and Redo without asking, so the fold was not carried to the line's words: it was lost, and the
    /// lines it hid stayed out of sight but the first.
    func testUndoAndRedoInAFoldedLineKeepItFolded() async throws {
        let text = "a\n\n- one two\n  - inner\n  - more\n\nend\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView
        fixture.window.makeFirstResponder(textView)
        fixture.coordinator.foldTracking.scanIfWaiting()
        let key = try XCTUnwrap(fixture.coordinator.foldTracking.regions.first).key
        fixture.coordinator.foldButtons.toggle(key)
        func attributes(of word: String) -> NSDictionary? {
            textView.textStorage?.attributes(at: (textView.string as NSString).range(of: word).location, effectiveRange: nil) as NSDictionary?
        }
        textView.setSelectedRange(NSRange(location: (text as NSString).range(of: " two").location, length: 0))
        await endTheEvent()
        textView.deleteBackward(nil)
        await endTheEvent()
        let keyAfterEdit = try XCTUnwrap(fixture.session.foldedKeys.first)
        XCTAssertNotEqual(keyAfterEdit, key)
        for _ in 0..<2 {
            fixture.coordinator.noteUndoManager.undo()
            await endTheEvent()
            XCTAssertEqual(textView.string, text)
            XCTAssertEqual(fixture.session.foldedKeys, [key])
            XCTAssertEqual(attributes(of: "inner"), attributes(of: "more"))
            fixture.coordinator.noteUndoManager.redo()
            await endTheEvent()
            XCTAssertEqual(fixture.session.foldedKeys, [keyAfterEdit])
            XCTAssertEqual(attributes(of: "inner"), attributes(of: "more"))
        }
        XCTAssertNotEqual(attributes(of: "more"), attributes(of: "end"))
    }

    /// The cursor in a drawn table would show its source: the table is only scrolled to.
    func testAnUndoneChangeInADrawnTableLeavesTheTableDrawn() async throws {
        let text = "| a | b |\n| --- | --- |\n| 1 | 2 |\n" + String(repeating: "\nline", count: 120)
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView
        fixture.coordinator.environment = LivePreviewEnvironment(
            root: try XCTUnwrap(fixture.session.vaultRoot), textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
            resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        fixture.coordinator.restyleEverything(in: textView)
        fixture.window.makeFirstResponder(textView)
        textView.insertText("9", replacementRange: (text as NSString).range(of: "1"))
        await endTheEvent()
        let noteEnd = NSRange(location: (text as NSString).length, length: 0)
        textView.setSelectedRange(noteEnd)
        textView.scrollRangeToVisible(noteEnd)
        await endTheEvent()
        XCTAssertFalse(fixture.coordinator.concealedEntries(in: textView).isEmpty, "The table is drawn.")
        fixture.coordinator.noteUndoManager.undo()
        await endTheEvent()
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(textView.selectedRange(), noteEnd)
        XCTAssertLessThan(textView.visibleRect.minY, 40)
    }

    func testAnUndoMadeWithoutTheKeyboardInTheNoteLeavesItsCursorAlone() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "one two three")
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        fixture.textView.setSelectedRange(NSRange(location: 3, length: 0))
        await endTheEvent()
        type("x", in: fixture)
        await endTheEvent()
        fixture.textView.setSelectedRange(NSRange(location: 10, length: 0))
        // As while a cell of a table is edited, whose ⌘Z undoes in the note.
        fixture.window.makeFirstResponder(nil)
        fixture.coordinator.noteUndoManager.undo()
        await endTheEvent()
        XCTAssertEqual(fixture.textView.string, "one two three")
        XCTAssertEqual(fixture.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    func testBoldMarksEveryPieceOfASelectionAsOneStep() async throws {
        let text = "one two **three** four"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView
        func selectedTexts() -> [String] { textView.selectedRanges.map { value in (textView.string as NSString).substring(with: value.rangeValue) } }
        func select(_ pieces: [String]) {
            textView.selectedRanges = pieces.map { piece in NSValue(range: (textView.string as NSString).range(of: piece)) }
        }
        select(["one", "three", "four"])
        await endTheEvent()
        XCTAssertTrue(fixture.coordinator.runKeyCommand(.bold, in: textView))
        await endTheEvent()
        XCTAssertEqual(textView.string, "**one** two **three** **four**", "A piece that is bold already stays bold.")
        XCTAssertEqual(selectedTexts(), ["one", "three", "four"])
        XCTAssertTrue(fixture.coordinator.runKeyCommand(.bold, in: textView))
        await endTheEvent()
        XCTAssertEqual(textView.string, "one two three four", "All of them are bold: it is taken off.")
        XCTAssertEqual(selectedTexts(), ["one", "three", "four"])
        fixture.coordinator.noteUndoManager.undo()
        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(selectedTexts(), ["one", "three", "four"])
    }
}
#endif
