/**
 * File: MathSnippetHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Math snippets in the iPad's and iPhone's note editor: expansions, tabstops, matrices, Undo, the Tab key of
 *              the bar above the keyboard, and the formula's preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(iOS)
import XCTest
import GraphiteCore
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
        XCTAssertEqual(undone.editor.text, "$x+@a$")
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

    private static func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { child in ((child as? UIButton).map { [$0] } ?? []) + buttons(in: child) }
    }
}
#endif
