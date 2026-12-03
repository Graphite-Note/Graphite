/**
 * File: ContinuedListMarkerTrackingTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Typing a list key by key: a marker typed right after the one Return put on a continued item confirms it, in the typing
 *              helpers both editors share and in the Mac editor itself, and Undo gives the typed marker back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class ContinuedListMarkerTrackingTests: XCTestCase {
    /// The keys of the recipe typed on an iPhone when the doubled marker was found.
    /// One Return after the last item continues the list, so "Bake" is an item too, as in Obsidian.
    static let recipeKeys = "Ingredients\n- 6 apples\n- 200 g flour\n- 100 g butter\nBake 45 minutes at 180 degrees."
    static let recipeText = "Ingredients\n- 6 apples\n- 200 g flour\n- 100 g butter\n- Bake 45 minutes at 180 degrees."

    /// Types `keys` one by one at the cursor through the typing helpers, as the editors do:
    /// each key's edit, or the key itself where there is none. The cursor starts at the end.
    private func type(_ keys: String, into text: inout String, tracking: inout ContinuedListMarkerTracking,
                      behavior: EditingBehavior = EditingBehavior()) {
        var cursor = NSRange(location: (text as NSString).length, length: 0)
        for key in keys {
            let source = text as NSString
            let edit = tracking.confirmation(with: behavior, replacing: cursor, with: String(key), in: source, selection: cursor)
                ?? tracking.typingEdit(with: behavior, replacing: cursor, with: String(key), in: source, selection: cursor)
                ?? MarkdownTextEdit(range: cursor, replacement: String(key), selectionAfter: NSRange(location: cursor.location + String(key).utf16.count, length: 0))
            text = source.replacingCharacters(in: edit.range, with: edit.replacement)
            cursor = edit.selectionAfter
        }
    }

    func testTheRecipeTypedKeyByKeyHasOneMarkerPerItem() {
        var text = "", tracking = ContinuedListMarkerTracking()
        type(Self.recipeKeys, into: &text, tracking: &tracking)
        XCTAssertEqual(text, Self.recipeText)
        text = ""; tracking = ContinuedListMarkerTracking()
        type("- 100 g butter\n\nBake", into: &text, tracking: &tracking)
        XCTAssertEqual(text, "- 100 g butter\nBake", "Return on the empty item ends the list.")
    }

    func testEachKindOfMarkerTypedAfterAContinuedItemConfirmsIt() {
        for (keys, expected) in [("- a\n- b", "- a\n- b"), ("- a\n* b", "- a\n- b"), ("1. a\n1. b", "1. a\n2. b"),
                                 ("- [ ] a\n- [ ] b", "- [ ] a\n- [ ] b"), ("- a\n- [ ] b", "- a\n- [ ] b"),
                                 ("- [ ] a\n- b", "- [ ] a\n- b"), ("> - a\n- b", "> - a\n> - b")] {
            var text = "", tracking = ContinuedListMarkerTracking()
            type(keys, into: &text, tracking: &tracking)
            XCTAssertEqual(text, expected, keys.debugDescription)
        }
    }

    /// Only the marker the editor put there is confirmed: one the person typed on a line of
    /// their own, a second one, or one after the cursor moved stays as typed.
    func testAMarkerTheEditorDidNotPutThereIsTypedAsItIs() {
        var text = "", tracking = ContinuedListMarkerTracking()
        type("- - a", into: &text, tracking: &tracking)
        XCTAssertEqual(text, "- - a", "A marker typed after one the person typed is text.")
        text = ""; tracking = ContinuedListMarkerTracking()
        type("- a\n- - b", into: &text, tracking: &tracking)
        XCTAssertEqual(text, "- a\n- - b", "Only the first typed marker confirms the continued one.")
        text = ""; tracking = ContinuedListMarkerTracking()
        type("- a\n", into: &text, tracking: &tracking)
        let source = text as NSString
        _ = tracking.typingEdit(with: EditingBehavior(), replacing: NSRange(location: 1, length: 0), with: "x", in: source, selection: NSRange(location: 1, length: 0))
        type("- b", into: &text, tracking: &tracking)
        XCTAssertEqual(text, "- a\n- - b", "Typing elsewhere forgets the continued marker.")
        var behavior = EditingBehavior()
        behavior.continuesLists = false
        text = ""; tracking = ContinuedListMarkerTracking()
        type("- a\n- b", into: &text, tracking: &tracking, behavior: behavior)
        XCTAssertEqual(text, "- a\n- b", "Without smart lists Return puts no marker, and the typed one stays.")
    }

    func testForgettingTheMarkerLeavesTheTypedOneAsText() {
        var text = "", tracking = ContinuedListMarkerTracking()
        type("- a\n-", into: &text, tracking: &tracking)
        tracking.forget()
        type(" b", into: &text, tracking: &tracking)
        XCTAssertEqual(text, "- a\n- - b")
    }

    #if os(macOS)
    /// Ends the event, as a key typed after a pause does, so its undo group closes.
    private func turnRunLoop() {
        RunLoop.current.run(until: Date.now.addingTimeInterval(0.05))
    }

    /// The Mac editor, typed into key by key: the recipe keeps one marker per item, and one
    /// Undo gives the typed marker back.
    func testTheMacEditorConfirmsATypedMarkerAndUndoGivesItBack() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "")
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        func typeInEditor(_ keys: String) {
            for key in keys {
                if key == "\n" { fixture.textView.insertNewline(nil) } else { fixture.textView.insertText(String(key), replacementRange: fixture.textView.selectedRange()) }
            }
        }
        typeInEditor(Self.recipeKeys)
        XCTAssertEqual(fixture.textView.string, Self.recipeText)
        XCTAssertEqual(fixture.session.text, Self.recipeText)

        let list = try await MacMarkdownEditorFixture(text: "")
        defer { list.tearDown() }
        list.window.makeFirstResponder(list.textView)
        for key in "- a\n" { if key == "\n" { list.textView.insertNewline(nil) } else { list.textView.insertText(String(key), replacementRange: list.textView.selectedRange()) } }
        turnRunLoop()
        list.textView.insertText("-", replacementRange: list.textView.selectedRange())
        turnRunLoop()
        list.textView.insertText(" ", replacementRange: list.textView.selectedRange())
        XCTAssertEqual(list.textView.string, "- a\n- ")
        turnRunLoop()
        list.coordinator.noteUndoManager.undo()
        XCTAssertEqual(list.textView.string, "- a\n- -", "One Undo gives back the typed marker.")
        list.textView.insertText(" ", replacementRange: list.textView.selectedRange())
        XCTAssertEqual(list.textView.string, "- a\n- - ", "After Undo the marker is typed as it is.")
    }
    #endif
}

