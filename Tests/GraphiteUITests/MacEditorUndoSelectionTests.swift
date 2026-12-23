/**
 * File: MacEditorUndoSelectionTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Undo and Redo of the Mac editor's commands put the cursor and the view back, and bold marks every piece
 *              of a selection.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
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
