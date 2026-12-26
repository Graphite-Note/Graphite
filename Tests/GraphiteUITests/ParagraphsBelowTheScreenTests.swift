/**
 * File: ParagraphsBelowTheScreenTests.swift
 * -----------------------------------------
 * Layer: UI tests
 * Description: TextKit forgets the paragraphs far below the screen at the next key, and nothing on screen changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 26/12/2026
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

    /// Looking for a place in the note, TextKit makes paragraphs that never come on screen, and keeps them all the same.
    func testParagraphsMadeWithoutComingOnScreenAreForgottenToo() async throws {
        let editor = try await makeEditor(text: Self.longNote)
        let textLayoutManager = try XCTUnwrap(editor.textView.textLayoutManager)
        let farBelow = (Self.longNote as NSString).range(of: "- item 500 ").location
        textLayoutManager.enumerateTextLayoutFragments(from: textLayoutManager.documentRange.location, options: []) { _ in true }
        XCTAssertFalse(try hasToMakeTheParagraph(at: farBelow, in: editor), "The walk made it.")
        editor.textView.setSelectedRange(NSRange(location: 6, length: 0))
        type("x", in: editor)
        XCTAssertTrue(try hasToMakeTheParagraph(at: farBelow, in: editor), "The key made TextKit forget it.")
    }

    /// TextKit makes the note's last hundred paragraphs again at nearly every key, however long they are: a key after the one
    /// that forgot leaves everything as it is.
    func testOnlyTheFirstKeyForgetsInANoteOfLongParagraphs() async throws {
        let note = (1...900).map { number in "- item \(number) " + String(repeating: "about the inverter and what it does ", count: 9) }.joined(separator: "\n")
        let editor = try await makeEditor(text: note)
        let textLayoutManager = try XCTUnwrap(editor.textView.textLayoutManager)
        let farBelow = (note as NSString).range(of: "- item 500 ").location
        textLayoutManager.enumerateTextLayoutFragments(from: textLayoutManager.documentRange.location, options: []) { _ in true }
        editor.textView.setSelectedRange(NSRange(location: 6, length: 0))
        type("x", in: editor)
        XCTAssertTrue(try hasToMakeTheParagraph(at: farBelow, in: editor), "The first key made TextKit forget it.")
        for _ in 1...3 { type("x", in: editor) }
        XCTAssertFalse(try hasToMakeTheParagraph(at: farBelow, in: editor), "Asked for it, TextKit made it, and it is kept.")
    }

    private func type(_ letter: String, in editor: MacMarkdownEditorFixture) {
        editor.textView.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
        layOutScreen(of: editor)
    }

    /// Whether TextKit has to make the paragraph at a character when it is asked for. The note's last ones it makes at any key.
    private func hasToMakeTheParagraph(at characterLocation: Int, in editor: MacMarkdownEditorFixture) throws -> Bool {
        let textLayoutManager = try XCTUnwrap(editor.textView.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let watcher = ParagraphWatcher(), editorDelegate = textLayoutManager.delegate
        textLayoutManager.delegate = watcher
        defer { textLayoutManager.delegate = editorDelegate }
        let location = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: characterLocation))
        textLayoutManager.enumerateTextLayoutFragments(from: location, options: []) { _ in false }
        return watcher.didMakeAParagraph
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

/// Stands in for the editor while a test asks for a paragraph, and hears whether TextKit has to make one.
private final class ParagraphWatcher: NSObject, NSTextLayoutManagerDelegate {
    private(set) var didMakeAParagraph = false

    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation,
                           in textElement: NSTextElement) -> NSTextLayoutFragment {
        didMakeAParagraph = true
        return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }
}
#endif
