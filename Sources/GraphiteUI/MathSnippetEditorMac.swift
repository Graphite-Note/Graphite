/**
 * File: MathSnippetEditorMac.swift
 * --------------------------------
 * Layer: UI
 * Description: Math snippets in the Mac's note editor: keys handed to `MathSnippetTyping` before AppKit types them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Answers a text change about to be made with a snippet; false leaves it to the editor.
    /// Text an input method composes, and changes made while the note has no keyboard, are not typing.
    func typeMathSnippet(replacing range: NSRange, with replacement: String, in textView: NSTextView) -> Bool {
        guard let library = actions.mathSnippets, !mathSnippetTyping.isCommittingComposedText, !textView.hasMarkedText(),
              textView.window?.firstResponder === textView else { return false }
        return mathSnippetTyping.handleTyping(replacing: range, with: replacement, in: mathSnippetEditor(of: textView), library: library)
    }

    /// Answers a key that reaches the editor as a command: Shift-Tab, Shift-Return and the shortcuts of the snippets.
    func pressMathSnippetKey(of command: EditorCommand, in textView: NSTextView) -> Bool {
        guard let library = actions.mathSnippets, let command = MathSnippetCommand(command), !textView.hasMarkedText(),
              !session.completion.isVisible else { return false }
        return mathSnippetTyping.handle(command, in: mathSnippetEditor(of: textView), library: library)
    }

    /// Colors the brackets of the formula at the cursor and shows its preview; called once the
    /// text and the cursor have settled after each key and each move of the cursor.
    func showMathFormulaHelp(in textView: NSTextView) {
        guard actions.mathSnippets != nil || mathSnippetTyping.formulaHelp.isShowing else { return }
        let source = currentSource(of: textView)
        mathSnippetTyping.formulaHelp.update(in: textView, source: source, library: actions.mathSnippets, configuration: configuration) { [styling] lineStart in
            styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: source)
        }
    }

    func hideMathFormulaHelp(in textView: NSTextView) {
        guard mathSnippetTyping.formulaHelp.isShowing else { return }
        mathSnippetTyping.formulaHelp.hide(in: textView)
    }

    fileprivate func whileCommittingComposedText(_ commit: () -> Void) {
        mathSnippetTyping.isCommittingComposedText = true
        commit()
        mathSnippetTyping.isCommittingComposedText = false
    }

    private func mathSnippetEditor(of textView: NSTextView) -> MathSnippetEditor {
        MathSnippetEditor(
            text: { self.currentSource(of: textView) },
            selection: { textView.selectedRange() },
            type: { typed in
                // AppKit's own typing, which joins the characters typed before it in one step of Undo.
                self.isMakingCommandEdit = true
                textView.insertText(typed, replacementRange: textView.selectedRange())
                self.isMakingCommandEdit = false
                self.noteUndoManager.beginStepOfItsOwn()
            },
            perform: { edit in self.perform(edit, in: textView) },
            select: { range in
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            },
            blockCheckpoint: { [styling] lineStart in styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: self.currentSource(of: textView)) },
            behavior: configuration.editingBehavior, notePath: session.path.rawValue)
    }
}

/// Composed text that is accepted. AppKit asks the delegate about it once it is no longer
/// marked, as if it was typed.
extension MarkdownMacTextView {
    override func unmarkText() {
        guard hasMarkedText(), let coordinator = delegate as? NativeMarkdownEditor.Coordinator else { return super.unmarkText() }
        coordinator.whileCommittingComposedText { super.unmarkText() }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard hasMarkedText(), let coordinator = delegate as? NativeMarkdownEditor.Coordinator else {
            return super.insertText(string, replacementRange: replacementRange)
        }
        coordinator.whileCommittingComposedText { super.insertText(string, replacementRange: replacementRange) }
    }
}
#endif
