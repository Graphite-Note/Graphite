/**
 * File: MacEditorFinishedTextTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Text that reaches the Mac editor whole, dragged within the note or pasted, arrives as it was and takes no other text with it.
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
final class MacEditorFinishedTextTests: XCTestCase {
    private func pasteboard(with text: String) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return pasteboard
    }

    /// Selects `dragged` and lets it go in front of `place`, as a drag within the note does. A text view offers its text as
    /// `.copy` and `.generic` (macOS 27.2), and Option leaves `.copy`; it never offers `.move`.
    private func drag(_ dragged: String, before place: String, offering operations: NSDragOperation = [.copy, .generic], in fixture: MacMarkdownEditorFixture) {
        let textView = fixture.textView, source = textView.string as NSString
        textView.keyCommandOwner = fixture.coordinator
        let draggedRange = source.range(of: dragged)
        textView.setSelectedRange(draggedRange)
        let screenRect = textView.firstRect(forCharacterRange: NSRange(location: source.range(of: place).location, length: 0), actualRange: nil)
        let windowRect = fixture.window.convertFromScreen(screenRect)
        let info = PasteboardDraggingInfo(pasteboard: pasteboard(with: dragged), window: fixture.window,
                                          location: NSPoint(x: windowRect.minX, y: windowRect.midY),
                                          sourceOperationMask: operations, source: textView)
        XCTAssertTrue(textView.performDragOperation(info))
    }

    /// AppKit inserted the item, the list was counted again down to the old place, and AppKit then deleted the item that
    /// stood there by now: "three" was gone and "four" was there twice.
    func testAListItemDraggedUpItsListMovesInOneEditAndTakesNoOtherItem() async throws {
        let list = "1. one\n2. two\n3. three\n4. four\n\nEnd"
        let fixture = try await MacMarkdownEditorFixture(text: list)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        drag("4. four\n", before: "2. two", in: fixture)
        XCTAssertEqual(fixture.textView.string, "1. one\n2. four\n3. two\n4. three\n\nEnd")
        fixture.coordinator.noteUndoManager.undo()
        XCTAssertEqual(fixture.textView.string, list)
        XCTAssertFalse(fixture.coordinator.noteUndoManager.canUndo, "One step.")
    }

    func testLinesLetGoOnThemselvesStay() async throws {
        let list = "1. one\n2. two\n3. three\n"
        let fixture = try await MacMarkdownEditorFixture(text: list)
        defer { fixture.tearDown() }
        drag("2. two\n", before: "wo\n", in: fixture)
        XCTAssertEqual(fixture.textView.string, list)
    }

    func testAListItemDraggedWithOptionIsCopied() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "1. one\n2. two\n3. three\n")
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        drag("3. three\n", before: "2. two", offering: .copy, in: fixture)
        XCTAssertEqual(fixture.textView.string, "1. one\n2. three\n3. two\n4. three\n")
    }

    func testAPastedMarkerOrLineBreakIsNoKey() async throws {
        func pasting(_ pasted: String, over selected: String, in text: String) async throws -> String {
            let fixture = try await MacMarkdownEditorFixture(text: text)
            defer { fixture.tearDown() }
            fixture.window.makeFirstResponder(fixture.textView)
            fixture.textView.setSelectedRange((text as NSString).range(of: selected))
            XCTAssertTrue(fixture.textView.readSelection(from: pasteboard(with: pasted), type: .string))
            return fixture.textView.string
        }
        let bracket = try await pasting("(", over: "foo", in: "call foo now")
        XCTAssertEqual(bracket, "call ( now", "Not the word in brackets.")
        let star = try await pasting("*", over: "foo", in: "call foo now")
        XCTAssertEqual(star, "call * now")
        let lineBreak = try await pasting("\n", over: "x", in: "- ax\n- b")
        XCTAssertEqual(lineBreak, "- a\n\n- b", "No new item.")
        // Pasted lines still count a numbered list again.
        let item = try await pasting("2. new\n", over: "x", in: "1. a\nx2. b\n")
        XCTAssertEqual(item, "1. a\n2. new\n3. b\n")
    }
}
#endif
