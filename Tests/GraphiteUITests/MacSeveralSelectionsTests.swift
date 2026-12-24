/**
 * File: MacSeveralSelectionsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Commands on a selection of several pieces on the Mac reach every piece, from the menus as from the
 *              keyboard, and Delete, Paste and a drag take no other text.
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
final class MacSeveralSelectionsTests: XCTestCase {
    /// The text and the selected texts after `command` on `pieces`, each found where it first stands in `text`.
    private func result(of command: EditorCommand, on pieces: [String], in text: String) throws -> (text: String, selected: [String]) {
        let source = text as NSString
        let (edits, selectionsAfter) = try XCTUnwrap(SelectedPiecesEditing.edits(for: command, on: pieces.map { piece in source.range(of: piece) },
                                                                                 in: source, indentUnit: "\t", tabSize: 4))
        var changed = source
        for edit in edits.reversed() { changed = changed.replacingCharacters(in: edit.range, with: edit.replacement) as NSString }
        return (changed as String, selectionsAfter.map { range in changed.substring(with: range) })
    }

    func testAShorterColourReplacesALongerOneWhileAnotherPieceTakesIt() throws {
        let highlighted = try result(of: .highlightColor(nil), on: ["one", "two"], in: "one ==🔴two== three")
        XCTAssertEqual(highlighted.text, "==one== ==two== three")
        XCTAssertEqual(highlighted.selected, ["one", "two"])
        let removed = try result(of: .highlightColor(nil), on: ["one", "two"], in: "==one== ==two== three")
        XCTAssertEqual(removed.text, "one two three")
    }

    func testEveryPieceBecomesALink() throws {
        let linked = try result(of: .insertWikilink, on: ["one", "two"], in: "one and two")
        XCTAssertEqual(linked.text, "[[one]] and [[two]]")
        XCTAssertEqual(linked.selected, ["one", "two"])
        XCTAssertEqual(try result(of: .insertMarkdownLink, on: ["one", "two"], in: "one and two").text, "[one]() and [two]()")
    }

    func testTheLinesOfEveryPieceBecomeHeadingsOrItemsUnlessAllAre() throws {
        let text = "alpha\nbeta\n## gamma\ndelta\n> epsilon"
        XCTAssertEqual(try result(of: .heading(2), on: ["lph", "gam", "eps"], in: text).text, "## alpha\nbeta\n## gamma\ndelta\n> ## epsilon")
        XCTAssertEqual(try result(of: .heading(2), on: ["lph", "eps"], in: "## alpha\nbeta\n> ## epsilon").text, "alpha\nbeta\n> epsilon")
        let items = try result(of: .bulletList, on: ["a", "b\nc"], in: "1. a\nx\nb\nc")
        XCTAssertEqual(items.text, "- a\nx\n- b\n- c")
        XCTAssertEqual(items.selected, ["a", "- b\n- c"])
        let numbered = try result(of: .numberedList, on: ["a", "b\nc"], in: "1. a\nx\nb\nc")
        XCTAssertEqual(numbered.text, "1. a\nx\n1. b\n2. c", "Each group of lines counts on its own.")
        XCTAssertEqual(try result(of: .numberedList, on: ["a", "b"], in: "1. a\nx\n1. b").text, "a\nx\nb")
        XCTAssertNil(SelectedPiecesEditing.edits(for: .insertTable, on: [NSRange(location: 0, length: 1), NSRange(location: 3, length: 1)],
                                                 in: "a b c", indentUnit: "\t", tabSize: 4))
    }

    /// The lines a tick adds pushed the later ones on: the last task was replaced by the first one's lines, and lost.
    func testRepeatingTasksTickedTogetherEachGetTheirNextOccurrence() throws {
        let text = "- [ ] water 🔁 every day 📅 2026-12-24\nbetween\n- [ ] read 🔁 every week\n- [ ] call\n"
        let ticked = try result(of: .task, on: ["water", "read", "call"], in: text)
        XCTAssertEqual(ticked.text, "- [ ] water 🔁 every day 📅 2026-12-25\n- [x] water 🔁 every day 📅 2026-12-24\nbetween\n"
            + "- [ ] read 🔁 every week\n- [x] read 🔁 every week\n- [x] call\n")
        XCTAssertEqual(ticked.selected, ["water", "read", "call"])
    }

    /// The editor's delegate answered for one range only, for which AppKit keeps the first piece of any selection.
    func testTheEditorKeepsEveryPieceOfASelectionAndDeletesNoOtherText() async throws {
        let text = "one two\n1. three\n2. four\n3. five\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let textView = fixture.textView, source = text as NSString
        func select(_ pieces: [String]) { textView.selectedRanges = pieces.map { piece in NSValue(range: source.range(of: piece)) } }
        func selectedTexts() -> [String] { textView.selectedRanges.map { value in (textView.string as NSString).substring(with: value.rangeValue) } }
        select(["one", "five"])
        XCTAssertEqual(selectedTexts(), ["one", "five"])
        fixture.window.makeFirstResponder(textView)
        select(["one ", "1. three\n"])
        textView.deleteBackward(nil)
        XCTAssertEqual(textView.string, "two\n1. four\n2. five\n", "Right under text a list is one only when it starts at 1.")
    }

    private let list = "1. one\n2. two\n3. three\n4. four\n5. five\n"

    /// An editor with the keyboard and `pieces` of its text selected.
    private func editor(text: String, selecting pieces: [String]) async throws -> MacMarkdownEditorFixture {
        let fixture = try await MacMarkdownEditorFixture(text: text)
        addTeardownBlock { @MainActor in fixture.tearDown() }
        fixture.textView.keyCommandOwner = fixture.coordinator
        fixture.window.makeFirstResponder(fixture.textView)
        fixture.textView.selectedRanges = pieces.map { piece in NSValue(range: (text as NSString).range(of: piece)) }
        return fixture
    }

    private func pasteboard(with text: String) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return pasteboard
    }

    private func expectOneUndoBringsBack(_ text: String, in fixture: MacMarkdownEditorFixture) {
        let selection = fixture.textView.selectedRanges
        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(fixture.textView.string, text)
        XCTAssertEqual(fixture.textView.selectedRanges.count, 2, "The pieces are selected again, not \(selection).")
        XCTAssertFalse(fixture.coordinator.noteUndoManager.canUndo, "One step.")
    }

    /// AppKit deleted the pieces at the places they had before the list was counted again.
    func testDeleteTakesThePiecesOnlyAndOneUndoBringsThemBack() async throws {
        let text = "8. a\n10. foo bar\n11. baz\n"
        for delete in [NSTextView.deleteBackward, NSTextView.deleteForward, NSTextView.deleteToEndOfLine, NSTextView.delete] {
            let fixture = try await editor(text: text, selecting: ["foo", "bar\n"])
            delete(fixture.textView)(nil)
            XCTAssertEqual(fixture.textView.string, "8. a\n9.  11. baz\n")
            expectOneUndoBringsBack(text, in: fixture)
        }
    }

    func testAPasteGoesInOnceAndAnAddressLinksEveryPiece() async throws {
        let fixture = try await editor(text: list, selecting: ["2. two\n", "4. four\n"])
        fixture.textView.pastingPasteboard = pasteboard(with: "2. two\n4. four\n")
        fixture.textView.paste(nil)
        XCTAssertEqual(fixture.textView.string, "1. one\n2. two\n3. four\n4. three\n5. five\n")
        expectOneUndoBringsBack(list, in: fixture)
        fixture.textView.pasteAsPlainText(nil)
        XCTAssertEqual(fixture.textView.string, "1. one\n2. two\n3. four\n4. three\n5. five\n")
        let words = try await editor(text: "one and two", selecting: ["one", "two"])
        words.textView.pastingPasteboard = pasteboard(with: "https://example.com")
        words.textView.paste(nil)
        XCTAssertEqual(words.textView.string, "[one](https://example.com) and [two](https://example.com)")
        expectOneUndoBringsBack("one and two", in: words)
    }

    func testComposedTextReplacesTheFirstPieceOnly() async throws {
        let fixture = try await editor(text: "one two three", selecting: ["one", "three"])
        let atSelection = NSRange(location: NSNotFound, length: 0)
        fixture.textView.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0), replacementRange: atSelection)
        fixture.textView.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0), replacementRange: atSelection)
        fixture.textView.insertText("K", replacementRange: atSelection)
        XCTAssertEqual(fixture.textView.string, "K two three")
    }

    func testTabShiftTabAndMoveLineReachTheLinesOfEveryPiece() async throws {
        let fixture = try await editor(text: list, selecting: ["two", "four"])
        fixture.textView.insertTab(nil)
        XCTAssertEqual(fixture.textView.string, "1. one\n\t1. two\n2. three\n\t1. four\n3. five\n")
        XCTAssertTrue(fixture.coordinator.runKeyCommand(.outdent, in: fixture.textView))
        XCTAssertEqual(fixture.textView.string, list)
        XCTAssertTrue(fixture.coordinator.runKeyCommand(.moveLinesUp, in: fixture.textView))
        XCTAssertEqual(fixture.textView.string, "1. two\n2. one\n3. four\n4. three\n5. five\n")
        XCTAssertEqual(fixture.textView.selectedRanges.map { value in (fixture.textView.string as NSString).substring(with: value.rangeValue) }, ["two", "four"])
    }

    func testPiecesDraggedWithinTheNoteMoveAsOneStep() async throws {
        let fixture = try await editor(text: list, selecting: ["2. two\n", "4. four\n"])
        let textView = fixture.textView
        let screenRect = textView.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: nil)
        let windowRect = fixture.window.convertFromScreen(screenRect)
        let info = PasteboardDraggingInfo(pasteboard: pasteboard(with: "2. two\n4. four\n"), window: fixture.window,
                                          location: NSPoint(x: windowRect.minX, y: windowRect.midY), sourceOperationMask: [.copy, .generic], source: textView)
        XCTAssertTrue(textView.performDragOperation(info))
        XCTAssertEqual(textView.string, "1. two\n2. four\n3. one\n4. three\n5. five\n")
        expectOneUndoBringsBack(list, in: fixture)
    }

    /// The menus know one selection of the note, so only the first piece was marked.
    func testAMenusCommandReachesEveryPieceAsOneStep() async throws {
        let text = "one two three\nfour"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.coordinator.resume(fixture.scrollView)
        let textView = fixture.textView, pieces = ["one", "three"].map { piece in NSValue(range: (text as NSString).range(of: piece)) }
        XCTAssertFalse(fixture.session.runsOnEachSelection(.bold), "One selection is the menu's to change.")
        textView.selectedRanges = pieces
        XCTAssertTrue(fixture.session.runsOnEachSelection(.bold))
        XCTAssertEqual(textView.string, "**one** two **three**\nfour")
        XCTAssertEqual(fixture.session.text, textView.string)
        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(textView.string, text)
        XCTAssertEqual(textView.selectedRanges, pieces)
        fixture.session.applyWhileShown(.bold, indentUnit: "\t", tabSize: 4)
        XCTAssertEqual(textView.string, "**one** two **three**\nfour", "The color panel's choice, too.")
        fixture.coordinator.suspend(fixture.scrollView)
        XCTAssertFalse(fixture.session.runsOnEachSelection(.bold), "No editor is shown.")
    }
}
#endif
