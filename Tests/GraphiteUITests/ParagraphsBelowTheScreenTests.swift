/**
 * File: ParagraphsBelowTheScreenTests.swift
 * -----------------------------------------
 * Layer: UI tests
 * Description: TextKit forgets the paragraphs far below the screen at the next key, and nothing on screen changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class ParagraphsBelowTheScreenTests: XCTestCase {
    private static let longNote = (1...900).map { number in
        number % 30 == 0 ? "$$\nx_{\(number)} = \\frac{a}{b}\n$$" : "- item \(number) about the inverter and what it does to a signal"
    }.joined(separator: "\n")

    func testAKeyTypedAfterReadingToTheEndForgetsTheParagraphsFarBelow() async throws {
        let editor = try await makeEditor(text: Self.longNote)
        let place = (Self.longNote as NSString).range(of: "- item 40 ").location
        let farBelow = (Self.longNote as NSString).range(of: "- item 800 ").location
        show((Self.longNote as NSString).length - 1, in: editor)
        editor.textView.setSelectedRange(NSRange(location: place + 9, length: 0))
        // Read to the end once more with the cursor left there.
        show((Self.longNote as NSString).length - 1, in: editor)
        show(place, in: editor)
        XCTAssertTrue(try isLaidOut(farBelow, in: editor.textView))
        let visibleTop = editor.textView.visibleRect.minY
        let shownBefore = try shownLines(in: editor)
        editor.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(try isLaidOut(farBelow + 1, in: editor.textView))
        layOutScreen(of: editor)
        XCTAssertFalse(shownBefore.isEmpty)
        XCTAssertEqual(try shownLines(in: editor).dropFirst(), shownBefore.dropFirst(), "The lines after the edited one.")
        XCTAssertEqual(editor.textView.visibleRect.minY, visibleTop)
        XCTAssertEqual(editor.textView.string, (Self.longNote as NSString).replacingCharacters(in: NSRange(location: place + 9, length: 0), with: "x"))

        // Scrolled down again, the far text is laid out with its styling and its drawn blocks.
        show(farBelow, in: editor)
        XCTAssertTrue(try isLaidOut(farBelow + 1, in: editor.textView))
        editor.textView.undoManager?.undo()
        XCTAssertEqual(editor.textView.string, Self.longNote)
    }

    /// The first letter does not wait for it: a click or tap puts the cursor in the note first.
    func testPuttingTheCursorInTheNoteForgetsThemBeforeTheFirstKey() async throws {
        let editor = try await makeEditor(text: Self.longNote)
        let place = (Self.longNote as NSString).range(of: "- item 40 ").location
        let farBelow = (Self.longNote as NSString).range(of: "- item 800 ").location
        show((Self.longNote as NSString).length - 1, in: editor)
        show(place, in: editor)
        XCTAssertTrue(try isLaidOut(farBelow, in: editor.textView))
        editor.textView.setSelectedRange(NSRange(location: place + 9, length: 0))
        XCTAssertFalse(try isLaidOut(farBelow, in: editor.textView))
    }

    func testANoteNotReadFarBelowTheScreenKeepsItsLayout() async throws {
        let editor = try await makeEditor(text: Self.longNote)
        let below = (Self.longNote as NSString).range(of: "- item 200 ").location
        show(below, in: editor)
        show(0, in: editor)
        editor.textView.setSelectedRange(NSRange(location: 6, length: 0))
        editor.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(try isLaidOut(below + 1, in: editor.textView))
    }

    /// Scrolls to a character and lays the screen out there, as the window does before it draws.
    private func show(_ characterLocation: Int, in editor: MacMarkdownEditorFixture) {
        editor.scrollToTop(ofCharacter: characterLocation)
        layOutScreen(of: editor)
    }

    private func layOutScreen(of editor: MacMarkdownEditorFixture) {
        editor.textView.layoutSubtreeIfNeeded()
        editor.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    private func makeEditor(text: String) async throws -> MacMarkdownEditorFixture {
        let editor = try await MacMarkdownEditorFixture(text: text)
        addTeardownBlock { @MainActor in editor.tearDown() }
        return editor
    }

    private func isLaidOut(_ characterLocation: Int, in textView: NSTextView) throws -> Bool {
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let location = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: characterLocation))
        return textLayoutManager.textLayoutFragment(for: location)?.state == .layoutAvailable
    }

    /// Where each paragraph on screen is, by its first character's distance from the text's end, which a letter typed above leaves alone.
    private func shownLines(in editor: MacMarkdownEditorFixture) throws -> [String] {
        let textLayoutManager = try XCTUnwrap(editor.textView.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let shown = editor.textView.visibleRect
        var lines: [String] = []
        let start = try XCTUnwrap(textLayoutManager.textViewportLayoutController.viewportRange?.location)
        textLayoutManager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: editor.textView.textContainerOrigin.y - shown.minY)
            guard frame.minY < shown.height else { return false }
            if frame.maxY > 0 {
                let distance = contentManager.offset(from: fragment.rangeInElement.endLocation, to: contentManager.documentRange.endLocation)
                lines.append("\(distance): \(Int(frame.minY.rounded())) \(Int(frame.height.rounded()))")
            }
            return true
        }
        return lines
    }
}
#endif
