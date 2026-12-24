/**
 * File: MathSnippetEditorMacTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Math snippets typed in the Mac's note editor: expansions, tabstops, matrices and Undo through AppKit's own
 *              text input.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import GraphiteTestSupport
import SwiftUI
import XCTest
@testable import GraphiteUI

@MainActor
final class MathSnippetEditorMacTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// An editor with the keyboard and LaTeX Suite's own snippets; `¦` is the cursor.
    private func makeEditor(_ marked: String, hasSnippets: Bool = true) async throws -> MacMarkdownEditorFixture {
        let cursor = (marked as NSString).range(of: "¦")
        let fixture = try await MacMarkdownEditorFixture(text: (marked as NSString).replacingCharacters(in: cursor, with: ""))
        self.fixture = fixture
        fixture.window.makeFirstResponder(fixture.textView)
        fixture.textView.setSelectedRange(NSRange(location: cursor.location, length: 0))
        guard hasSnippets else { return fixture }
        let store = VaultStore(root: try TemporaryVault.make(for: self).root)
        let library = MathSnippetLibrary(store: { store })
        await library.readNow()
        fixture.coordinator.actions.mathSnippets = library
        return fixture
    }

    /// Types as AppKit does once it has read the keys.
    private func type(_ strokes: String, in editor: MacMarkdownEditorFixture) {
        for stroke in strokes {
            switch stroke {
            case "⇥": editor.textView.insertTab(nil)
            case "⇤": _ = editor.coordinator.runKeyCommand(.outdent, in: editor.textView)
            case "↵": editor.textView.insertNewline(nil)
            case "⇧": _ = editor.coordinator.runKeyCommand(.lineBreakInItem, in: editor.textView)
            case "⌫": editor.textView.deleteBackward(nil)
            case "↶": editor.coordinator.noteUndoManager.undo()
            default: editor.textView.insertText(String(stroke), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
    }

    private func marked(_ editor: MacMarkdownEditorFixture) -> String {
        let source = editor.textView.string as NSString, selection = editor.textView.selectedRange()
        return source.replacingCharacters(in: selection, with: selection.length == 0 ? "¦" : "⟦" + source.substring(with: selection) + "⟧")
    }

    func testAFormulaIsTypedWithSnippetsTabstopsAndAFraction() async throws {
        let editor = try await makeEditor("Let ¦")
        type("mk", in: editor)
        XCTAssertEqual(marked(editor), "Let ${}¦{}$")
        type("@a", in: editor)
        XCTAssertEqual(marked(editor), "Let ${}\\alpha¦{}$")
        type("+x/y⇥", in: editor)
        XCTAssertEqual(marked(editor), "Let ${}\\alpha+\\frac{x}{y}¦{}$")
        type("⇥", in: editor)
        XCTAssertEqual(marked(editor), "Let ${}\\alpha+\\frac{x}{y}{}$¦")
        XCTAssertEqual(editor.session.text, "Let ${}\\alpha+\\frac{x}{y}{}$")
    }

    func testUndoGivesBackTheTriggerThenTheTyping() async throws {
        let editor = try await makeEditor("$x+¦$")
        type("@a", in: editor)
        XCTAssertEqual(editor.textView.string, "$x+\\alpha$")
        type("↶", in: editor)
        XCTAssertEqual(marked(editor), "$x+@a¦$", "The trigger is not selected: the next letter would replace it.")
        type("↶", in: editor)
        XCTAssertFalse(editor.textView.string.contains("a"), "The trigger's last letter goes next: \(editor.textView.string)")
        XCTAssertFalse(editor.coordinator.mathSnippetTyping.isFillingIn)
    }

    func testTabstopsStayInPlaceWhileTheOthersAreFilledIn() async throws {
        let editor = try await makeEditor("$$\n¦\n$$")
        type("dint", in: editor)
        XCTAssertEqual(marked(editor), "$$\n\\int_{⟦0⟧}^{1}  \\, dx \n$$")
        type("a⇥b⇥", in: editor)
        XCTAssertEqual(marked(editor), "$$\n\\int_{a}^{b} ¦ \\, dx \n$$")
        type("⇤", in: editor)
        XCTAssertEqual(marked(editor), "$$\n\\int_{a}^{⟦b⟧}  \\, dx \n$$")
    }

    func testMatrixKeys() async throws {
        let editor = try await makeEditor("$$\n¦\n$$")
        type("pmat", in: editor)
        type("a⇥b↵c⇥d⇧", in: editor)
        XCTAssertEqual(marked(editor), "$$\n\\begin{pmatrix}\na & b \\\\\nc & d\n\\end{pmatrix}¦\n$$")
    }

    func testBackspaceInAnEmptyFormulaTakesBothSigns() async throws {
        let editor = try await makeEditor("a $¦$ b")
        type("⌫", in: editor)
        XCTAssertEqual(marked(editor), "a ¦ b")
    }

    func testProseListsAndPairsAreAsBefore() async throws {
        let editor = try await makeEditor("- item¦")
        type("↵", in: editor)
        XCTAssertEqual(marked(editor), "- item\n- ¦")
        type("⇥", in: editor)
        XCTAssertEqual(marked(editor), "- item\n\t- ¦")
        type("(x", in: editor)
        XCTAssertEqual(marked(editor), "- item\n\t- (x¦)")
    }

    func testTextBeingComposedExpandsNothing() async throws {
        let editor = try await makeEditor("$@¦$")
        editor.textView.setMarkedText("a", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.textView.hasMarkedText())
        XCTAssertEqual(editor.textView.string, "$@a$")
        editor.textView.unmarkText()
        XCTAssertEqual(editor.textView.string, "$@a$")

        // An input method that puts its text in the composed one's place.
        let accepted = try await makeEditor("$@¦$")
        accepted.textView.setMarkedText("a", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        accepted.textView.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(accepted.textView.hasMarkedText())
        XCTAssertEqual(accepted.textView.string, "$@a$")
        type("+@a", in: accepted)
        XCTAssertEqual(accepted.textView.string, "$@a+\\alpha$", "What is typed after it expands again.")
    }

    /// One character that is pasted is text like a longer one, not a key.
    func testAPastedCharacterExpandsNothing() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        func paste(_ text: String, in editor: MacMarkdownEditorFixture) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            XCTAssertTrue(editor.textView.readSelection(from: pasteboard, type: .string))
        }
        let editor = try await makeEditor("$x¦$")
        paste("2", in: editor)
        XCTAssertEqual(editor.textView.string, "$x2$")
        type("+x2", in: editor)
        XCTAssertEqual(editor.textView.string, "$x2+x_{2}$", "What is typed after it expands again.")

        let selected = try await makeEditor("$x+y¦$")
        selected.textView.setSelectedRange(NSRange(location: 1, length: 3))
        paste("C", in: selected)
        XCTAssertEqual(selected.textView.string, "$C$", "The pasted letter takes the selection's place.")
    }

    /// Edit > Transformations changes the letter that is selected, which looks like typing over it.
    func testMakeUpperCaseOnALetterExpandsNothing() async throws {
        let editor = try await makeEditor("$u¦$")
        editor.textView.setSelectedRange(NSRange(location: 1, length: 1))
        editor.textView.uppercaseWord(nil)
        XCTAssertEqual(editor.textView.string, "$U$")
        editor.textView.setSelectedRange(NSRange(location: 1, length: 1))
        type("U", in: editor)
        XCTAssertEqual(editor.textView.string, "$\\underbrace{ U }_{  }$", "A typed letter still wraps the selection.")
    }

    // MARK: Settings

    /// `--` became a dash in the Snippets sheet, and `"` a curly quote that ends no string.
    func testTheSnippetsSheetKeepsHyphensAndQuotesAsTyped() async throws {
        let store = VaultStore(root: try TemporaryVault.make(for: self).root)
        let library = MathSnippetLibrary(store: { store })
        await library.readNow()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: MathSnippetTextSheet(kind: .snippets, library: library))
        window.showInvisibly()
        func textView(in view: NSView?) -> NSTextView? {
            (view as? NSTextView) ?? view?.subviews.lazy.map { subview in textView(in: subview) }.first { found in found != nil } ?? nil
        }
        try await waitUntil("the editor has its text view, which replaces nothing") {
            guard let textView = textView(in: window.contentView) else { return false }
            return !textView.isAutomaticDashSubstitutionEnabled && !textView.isAutomaticQuoteSubstitutionEnabled && !textView.isAutomaticTextReplacementEnabled
        }
    }

    // MARK: The formula at the cursor

    /// The colors TextKit draws over the note's own, by the text they are on.
    private func renderingColors(_ attribute: NSAttributedString.Key, in editor: MacMarkdownEditorFixture) -> [String: NSColor] {
        guard let textLayoutManager = editor.textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager else { return [:] }
        var colors: [String: NSColor] = [:]
        let documentStart = contentManager.documentRange.location
        textLayoutManager.enumerateRenderingAttributes(from: documentStart, reverse: false) { _, attributes, range in
            guard let color = attributes[attribute] as? NSColor else { return true }
            let location = contentManager.offset(from: documentStart, to: range.location)
            let written = NSRange(location: location, length: contentManager.offset(from: range.location, to: range.endLocation))
            colors["\(location)" + (editor.textView.string as NSString).substring(with: written)] = color
            return true
        }
        return colors
    }

    func testBracketsAreColoredWhileTheCursorIsInTheirFormula() async throws {
        let editor = try await makeEditor("Let $(a+[b]¦$ be")
        type(")", in: editor)
        XCTAssertEqual(marked(editor), "Let $(a+[b])¦$ be")
        let colors = renderingColors(.foregroundColor, in: editor)
        XCTAssertEqual(Set(colors.keys), ["5(", "8[", "10]", "11)"])
        XCTAssertEqual(colors["5("], colors["11)"])
        XCTAssertNotEqual(colors["5("], colors["8["])
        XCTAssertEqual(Set(renderingColors(.backgroundColor, in: editor).keys), ["5(", "11)"])

        type("(", in: editor)
        type("x", in: editor)
        XCTAssertEqual(marked(editor), "Let $(a+[b])(x¦)$ be")
        XCTAssertEqual(Set(renderingColors(.backgroundColor, in: editor).keys), ["12(", "14)"], "The pair follows the cursor.")

        editor.textView.setSelectedRange(NSRange(location: 1, length: 0))
        XCTAssertEqual(renderingColors(.foregroundColor, in: editor), [:])
        XCTAssertEqual(renderingColors(.backgroundColor, in: editor), [:])
        XCTAssertFalse(editor.coordinator.mathSnippetTyping.formulaHelp.isShowing)
    }

    func testThePreviewFollowsTheFormulaAndLeavesWithTheCursor() async throws {
        let editor = try await makeEditor("One line\n\nAnother\n\nLet $x¦$ be")
        let preview = editor.coordinator.mathSnippetTyping.formulaHelp.preview
        type("/2", in: editor)
        XCTAssertEqual(marked(editor), "One line\n\nAnother\n\nLet $\\frac{x}{2¦}$ be")
        try await waitUntil("the preview is drawn") { preview.cardFrame != nil }
        let cursorLine = try XCTUnwrap(editor.textView.window).convertFromScreen(editor.textView.firstRect(forCharacterRange: editor.textView.selectedRange(), actualRange: nil))
        let card = try XCTUnwrap(preview.cardFrame)
        XCTAssertGreaterThan(card.height, 20)
        XCTAssertLessThanOrEqual(card.maxY, editor.textView.convert(cursorLine, from: nil).minY, "Above the line, never over it.")

        // Half a command cannot be drawn, so the last drawing stays.
        type("\\alph", in: editor)
        try await waitUntil("the formula was looked at again") { !preview.isWaitingToDraw }
        XCTAssertNotNil(preview.cardFrame)

        editor.textView.setSelectedRange(NSRange(location: 1, length: 0))
        XCTAssertNil(preview.cardFrame)
        XCTAssertFalse(preview.isShowing)
    }

    /// The note scrolls under the window's bar, which hid the card of a formula on the first lines below it.
    func testThePreviewIsNotPlacedUnderTheWindowsBar() async throws {
        let lines = String(repeating: "A line of the note.\n", count: 60)
        let editor = try await makeEditor(lines + "Let $x¦$ be\n" + lines)
        let scrollView = try XCTUnwrap(editor.textView.enclosingScrollView)
        let barHeight: CGFloat = 120
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: barHeight, left: 0, bottom: 0, right: 0)
        func cursorLine() -> CGRect {
            let onScreen = editor.textView.firstRect(forCharacterRange: editor.textView.selectedRange(), actualRange: nil)
            return editor.textView.convert(editor.window.convertFromScreen(onScreen), from: nil)
        }
        // The formula's line stands just below the bar: a card above it would be behind the bar.
        editor.textView.scrollRangeToVisible(editor.textView.selectedRange())
        editor.textView.layoutSubtreeIfNeeded()
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: editor.textView.convert(cursorLine().origin, to: scrollView.contentView).y - barHeight - 10))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        type("/2", in: editor)
        let preview = editor.coordinator.mathSnippetTyping.formulaHelp.preview
        try await waitUntil("the preview is drawn") { preview.cardFrame != nil }

        let card = editor.textView.convert(try XCTUnwrap(preview.cardFrame), to: scrollView)
        let topOfCard = scrollView.isFlipped ? card.minY : scrollView.bounds.maxY - card.maxY
        XCTAssertGreaterThanOrEqual(topOfCard, barHeight, "The card is below the bar.")
    }

    func testThePreviewIsPlacedBesideTheFormula() {
        let visible = CGRect(x: 0, y: 100, width: 400, height: 300), size = CGSize(width: 120, height: 40)
        func frame(_ formula: CGRect, cursorLine: CGRect, prefersAbove: Bool = true) -> CGRect {
            MathSnippetPreviewPlacement.frame(size: size, formula: formula, cursorLine: cursorLine, visible: visible, prefersAbove: prefersAbove)
        }
        let line = CGRect(x: 50, y: 250, width: 30, height: 20)
        XCTAssertEqual(frame(line, cursorLine: line).origin, CGPoint(x: 50, y: 206))
        XCTAssertEqual(frame(line, cursorLine: line, prefersAbove: false).origin, CGPoint(x: 50, y: 274))
        let firstLine = CGRect(x: 350, y: 105, width: 30, height: 20)
        XCTAssertEqual(frame(firstLine, cursorLine: firstLine).origin, CGPoint(x: 276, y: 129), "No room above; and inside the note's right edge.")
        // A formula taller than the screen.
        let tall = CGRect(x: 0, y: 0, width: 10, height: 1000)
        XCTAssertEqual(frame(tall, cursorLine: CGRect(x: 0, y: 380, width: 1, height: 20)).minY, 104)
        XCTAssertEqual(frame(tall, cursorLine: CGRect(x: 0, y: 110, width: 1, height: 20)).maxY, 396)
    }

    func testWithoutTheCorePluginTheKeysTypeThemselves() async throws {
        let editor = try await makeEditor("$¦$", hasSnippets: false)
        type("@a", in: editor)
        XCTAssertEqual(marked(editor), "$@a¦$")
        XCTAssertFalse(editor.coordinator.mathSnippetTyping.formulaHelp.isShowing)
        XCTAssertEqual(renderingColors(.foregroundColor, in: editor), [:])
    }
}
#endif
