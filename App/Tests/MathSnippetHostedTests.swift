/**
 * File: MathSnippetHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Math snippets in the iPad's and iPhone's note editor: expansions, tabstops, matrices, Undo, the Tab key of
 *              the bar above the keyboard, the formula's preview, composed, dictated and written text, and the
 *              time a key takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MathSnippetHostedTests: XCTestCase {
    /// Opens a note to type in, with LaTeX Suite's own snippets; `¦` is the cursor.
    private func openNote(_ marked: String, isOn: Bool = true) async throws -> HostedNoteEditor {
        let cursor = (marked as NSString).range(of: "¦")
        let hosted = try await HostedNoteEditor.open((marked as NSString).replacingCharacters(in: cursor, with: ""), for: self)
        let wasOn = hosted.workspace.preferences.isEnabled(.mathSnippets)
        addTeardownBlock { @MainActor in hosted.workspace.setCorePluginEnabled(.mathSnippets, wasOn) }
        hosted.workspace.setCorePluginEnabled(.mathSnippets, isOn)
        try await waitUntil("the editor follows the switch") { (hosted.coordinator?.actions.mathSnippets != nil) == isOn }
        if isOn { await hosted.workspace.mathSnippets.readNow() }
        // A simulator counts the Mac's keyboard as attached, which leaves the iPad's bar out.
        hosted.editor.isHardwareKeyboardAttached = { false }
        hosted.editor.beginEditing()
        hosted.editor.selectedRange = NSRange(location: cursor.location, length: 0)
        return hosted
    }

    /// Types as UIKit does: it asks the editor first, then changes the text itself.
    private func type(_ strokes: String, in hosted: HostedNoteEditor) throws {
        let editor = hosted.editor, coordinator = try XCTUnwrap(hosted.coordinator)
        for stroke in strokes {
            switch stroke {
            case "⇤": coordinator.run(.outdent, in: editor)
            case "⇧": coordinator.run(.lineBreakInItem, in: editor)
            case "↶": editor.undoManager?.undo()
            case "⌫":
                let selection = editor.selectedRange
                let range = selection.length > 0 ? selection : NSRange(location: max(0, selection.location - 1), length: 1)
                if editor.delegate?.textView?(editor, shouldChangeTextIn: range, replacementText: "") != false { editor.deleteBackward() }
            default:
                let typed = stroke == "⇥" ? "\t" : stroke == "↵" ? "\n" : String(stroke)
                if editor.delegate?.textView?(editor, shouldChangeTextIn: editor.selectedRange, replacementText: typed) != false { editor.insertText(typed) }
            }
        }
    }

    private func marked(_ hosted: HostedNoteEditor) -> String {
        let source = hosted.editor.text as NSString, selection = hosted.editor.selectedRange
        return source.replacingCharacters(in: selection, with: selection.length == 0 ? "¦" : "⟦" + source.substring(with: selection) + "⟧")
    }

    func testAFormulaIsTypedWithSnippetsTabstopsAndAFraction() async throws {
        let hosted = try await openNote("Let ¦")
        try type("mk@a+x/y⇥", in: hosted)
        XCTAssertEqual(marked(hosted), "Let ${}\\alpha+\\frac{x}{y}¦{}$")
        try type("⇥ be", in: hosted)
        XCTAssertEqual(marked(hosted), "Let ${}\\alpha+\\frac{x}{y}{}$ be¦")
        XCTAssertEqual(hosted.session.text, "Let ${}\\alpha+\\frac{x}{y}{}$ be")
    }

    /// HUNT-1912: the on-screen keyboard makes the first letter of a line a capital by itself.
    func testATriggerAtTheStartOfALineExpandsWithTheKeyboardsCapital() async throws {
        let hosted = try await openNote("Some words\n\n¦")
        XCTAssertEqual(hosted.editor.autocapitalizationType, .sentences)
        try type("Mk@a⇥", in: hosted)
        XCTAssertEqual(marked(hosted), "Some words\n\n${}\\alpha{}$¦")
        try type(" and Mk", in: hosted)
        XCTAssertEqual(marked(hosted), "Some words\n\n${}\\alpha{}$ and Mk¦", "Inside a sentence a capital is meant.")
    }

    func testMatrixKeysAndBackspace() async throws {
        let hosted = try await openNote("$$\n¦\n$$")
        try type("pmata⇥b↵c⇥d⇧", in: hosted)
        XCTAssertEqual(marked(hosted), "$$\n\\begin{pmatrix}\na & b \\\\\nc & d\n\\end{pmatrix}¦\n$$")
        let empty = try await openNote("a $¦$ b")
        try type("⌫", in: empty)
        XCTAssertEqual(marked(empty), "a ¦ b")
    }

    func testShiftTabGoesBackAndUndoGivesTheTriggerBack() async throws {
        let hosted = try await openNote("$$\n¦\n$$")
        try type("dinta⇥b⇤", in: hosted)
        XCTAssertEqual(marked(hosted), "$$\n\\int_{⟦a⟧}^{b}  \\, dx \n$$")
        let undone = try await openNote("$x+¦$")
        try type("@a", in: undone)
        XCTAssertEqual(undone.editor.text, "$x+\\alpha$")
        try type("↶", in: undone)
        // The trigger is not selected: the next letter would replace it.
        try await waitUntil("the cursor stands after the trigger") { self.marked(undone) == "$x+@a¦$" }
    }

    /// HUNT-1250: the colors of a formula's brackets stayed on screen after the cursor had left it.
    func testTheBracketsOnScreenFollowTheCursor() async throws {
        let hosted = try await openNote("Let $\\frac{x¦}{y}$ be"), editor = hosted.editor
        editor.tintColor = .clear // No blinking cursor in the pictures.
        let formula = editor.convert(editor.bounds, to: nil), window = try XCTUnwrap(editor.window)
        func picture() async throws -> Data {
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 200)
            let renderer = UIGraphicsImageRenderer(bounds: formula)
            return try XCTUnwrap(renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }.pngData())
        }
        func isDrawnAsItIs(_ what: String) async throws {
            hosted.coordinator?.mathSnippetTyping.formulaHelp.preview.hide()
            let onScreen = try await picture()
            editor.setNeedsDisplay()
            let drawnAgain = try await picture()
            XCTAssertEqual(onScreen, drawnAgain, what)
        }
        editor.selectedRange = NSRange(location: 14, length: 0)
        try await isDrawnAsItIs("In the second pair")
        editor.selectedRange = NSRange(location: 17, length: 0)
        try await isDrawnAsItIs("Past the formula, with no brackets in color")
    }

    func testTheBarAboveTheKeyboardHasATabKeyInAFormulaOnly() async throws {
        let hosted = try await openNote("Some words $(a¦)$ here")
        let bar = try XCTUnwrap(hosted.editor.inputAccessoryView)
        func tabKey() -> UIButton? { Self.buttons(in: bar).first { button in button.accessibilityLabel == "Tab" } }
        let key = try XCTUnwrap(tabKey(), "In a formula.")
        XCTAssertEqual(hosted.editor.autocorrectionType, .no)
        key.sendActions(for: bar is PhoneKeyboardBar ? .primaryActionTriggered : .touchUpInside)
        XCTAssertEqual(marked(hosted), "Some words $(a)¦$ here")
        hosted.editor.selectedRange = NSRange(location: 2, length: 0)
        XCTAssertNil(tabKey(), "Among words the button links to a note again.")
        XCTAssertEqual(hosted.editor.autocorrectionType, .default)
    }

    func testThePreviewShowsWhileTheCursorIsInTheFormula() async throws {
        let hosted = try await openNote("One line\n\nAnother\n\nLet $x¦$ be")
        let preview = try XCTUnwrap(hosted.coordinator).mathSnippetTyping.formulaHelp.preview
        try type("/2", in: hosted)
        try await waitUntil("the preview is drawn") { preview.cardFrame != nil && !preview.isWaitingToDraw }
        let caret = hosted.editor.caretRect(for: try XCTUnwrap(hosted.editor.selectedTextRange).end)
        XCTAssertLessThanOrEqual(try XCTUnwrap(preview.cardFrame).maxY, caret.minY + 1, "Above the line, never over it.")
        hosted.editor.selectedRange = NSRange(location: 2, length: 0)
        XCTAssertNil(preview.cardFrame)
    }

    func testWithTheCorePluginOffTheKeysTypeThemselves() async throws {
        let hosted = try await openNote("$¦$", isOn: false)
        try type("@a/2", in: hosted)
        XCTAssertEqual(marked(hosted), "$@a/2¦$")
        XCTAssertEqual(hosted.coordinator?.mathSnippetTyping.formulaHelp.isShowing, false)
    }

    /// A text input method's marked text, and what it becomes once accepted, expand nothing.
    func testTextBeingComposedExpandsNothing() async throws {
        // The same stroke, typed, does expand: what follows is not expanded because it is composed.
        let typed = try await openNote("$@¦$")
        try type("a", in: typed)
        XCTAssertEqual(typed.editor.text, "$\\alpha$")

        let hosted = try await openNote("$@¦$"), editor = hosted.editor
        editor.setMarkedText("a", selectedRange: NSRange(location: 1, length: 0))
        let marked = try XCTUnwrap(editor.markedTextRange)
        let range = NSRange(location: editor.offset(from: editor.beginningOfDocument, to: marked.start), length: 1)
        // UIKit asks about the composed text while it is still marked.
        XCTAssertEqual(editor.delegate?.textView?(editor, shouldChangeTextIn: range, replacementText: "a"), true)
        XCTAssertEqual(editor.text, "$@a$")
        editor.unmarkText()
        XCTAssertEqual(editor.text, "$@a$")

        let inserted = try await openNote("$@¦$")
        inserted.editor.setMarkedText("a", selectedRange: NSRange(location: 1, length: 0))
        inserted.editor.insertText("a")
        XCTAssertNil(inserted.editor.markedTextRange)
        XCTAssertEqual(inserted.editor.text, "$@a$")
    }

    /// Text that comes in one piece, as a dictated phrase or a suggestion of the keyboard does, is not a key. Dictation itself
    /// does not run in the simulator.
    func testTextInsertedInOnePieceExpandsNothing() async throws {
        let hosted = try await openNote("$¦$")
        hosted.editor.insertText("@a")
        XCTAssertEqual(hosted.editor.text, "$@a$")
    }

    /// Text Apple Pencil writes is stood in for by an interaction that says it is being written.
    func testTextWrittenWithScribbleExpandsNothing() async throws {
        let hosted = try await openNote("$@¦$"), editor = hosted.editor
        XCTAssertTrue(editor.interactions.contains { interaction in interaction is UIScribbleInteraction },
                      "The editor asks the system whether it is being written in.")
        let writing = WritingScribbleInteraction(delegate: ScribbleDelegate())
        editor.addInteraction(writing)
        try type("a", in: hosted)
        XCTAssertEqual(marked(hosted), "$@a¦$")
        editor.removeInteraction(writing)
        try type("@b", in: hosted)
        XCTAssertEqual(marked(hosted), "$@a\\beta¦$")
    }

    /// The check of each key, on the device or simulator the tests run on, with LaTeX Suite's default snippets.
    func testTheTimeOfAKeyWithTheDefaultSnippets() async throws {
        let hosted = try await openNote("¦")
        let engine = try XCTUnwrap(hosted.workspace.mathSnippets.engine)
        let count = engine.collection.snippetCount
        XCTAssertGreaterThan(count, 190)
        let filler = String(repeating: "Some text with $x_{1} + \\alpha$ and more words after it, as a lecture note has them.\n\n$$\n\\sum_{i=1}^{n} i^{2}\n$$\n\n", count: 400)
        let places = [("text", filler + "¦\n" + filler, "The quick brown fox jumps over the lazy dog and, once more, over it. "),
                      ("inline math", filler + "Let $¦$ be\n" + filler, "x_1 + 2y - z = 3 \\cdot (a + b) + c, d > e ; f < g "),
                      ("display math", filler + "$$\n¦\n$$\n" + filler, "x_1 + 2y - z = 3 \\cdot (a + b) + c, d > e ; f < g ")]
        for (name, note, strokes) in places {
            let cursor = (note as NSString).range(of: "¦")
            let text = (note as NSString).replacingCharacters(in: cursor, with: "") as NSString
            // The editor keeps the scanner's state near the cursor, so a key does not read the note from its top.
            let lineStart = text.lineRange(for: NSRange(location: cursor.location, length: 0)).location
            let checkpoint = MarkdownStyleScanner.blockCheckpoint(atLineStart: lineStart, in: text, resumingFrom: nil)
            var durations: [Duration] = []
            for _ in 0..<20 {
                var current = text, position = cursor.location
                for character in strokes {
                    let press = MathSnippetKeyPress(key: MathSnippetKey(character: String(character)), text: current,
                                                    selection: NSRange(location: position, length: 0), tabstops: nil, notePath: nil)
                    let start = ContinuousClock.now
                    _ = engine.response(to: press, blockCheckpoint: { _ in checkpoint }, runFunction: { _, _ in .declined })
                    durations.append(ContinuousClock.now - start)
                    current = current.replacingCharacters(in: NSRange(location: position, length: 0), with: String(character)) as NSString
                    position += 1
                }
            }
            durations.sort()
            let median = durations[durations.count / 2], late = durations[durations.count * 99 / 100]
            print("MATH per key in \(name): median \(median), 99th of 100 \(late), of \(durations.count) keys, \(count) snippets, \(text.length) characters")
            XCTAssertLessThan(median, .milliseconds(5), name)
        }
    }

    private final class ScribbleDelegate: NSObject, UIScribbleInteractionDelegate {}

    private final class WritingScribbleInteraction: UIScribbleInteraction {
        override var isHandlingWriting: Bool { true }
    }

    private static func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { child in ((child as? UIButton).map { [$0] } ?? []) + buttons(in: child) }
    }
}
#endif
