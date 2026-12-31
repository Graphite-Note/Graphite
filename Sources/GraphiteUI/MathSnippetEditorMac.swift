/**
 * File: MathSnippetEditorMac.swift
 * --------------------------------
 * Layer: UI
 * Description: Math snippets in the Mac's note editor: keys handed to `MathSnippetTyping` before AppKit types them.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Answers a text change about to be made with a snippet; false leaves it to the editor.
    /// Text an input method composes, a paste, and changes made while the note has no keyboard, are not typing.
    func typeMathSnippet(replacing range: NSRange, with replacement: String, in textView: NSTextView) -> Bool {
        guard let library = actions.mathSnippets, !mathSnippetTyping.isInsertingFinishedText, !textView.hasMarkedText(),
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
        mathSnippetTyping.formulaHelp.update(in: textView, source: source, library: actions.mathSnippets, configuration: configuration,
                                             macros: { [styling] formula, location in
            styling.textState.formulaDefinitions.known.macros(neededBy: formula, before: location)
        }) { [styling] lineStart in
            styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: source)
        }
    }

    func hideMathFormulaHelp(in textView: NSTextView) {
        guard mathSnippetTyping.formulaHelp.isShowing else { return }
        mathSnippetTyping.formulaHelp.hide(in: textView)
    }

    /// A paste can commit composed text on its way, so what was going on before is put back.
    fileprivate func whileInsertingFinishedText<Result>(_ insert: () -> Result) -> Result {
        let wasInserting = mathSnippetTyping.isInsertingFinishedText
        mathSnippetTyping.isInsertingFinishedText = true
        defer { mathSnippetTyping.isInsertingFinishedText = wasInserting }
        return insert()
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
            placeCursorOnUndo: { cursor in
                self.noteUndoManager.registerUndo(withTarget: textView) { textView in
                    textView.setSelectedRange(NSRange(location: min(cursor, textView.string.utf16.count), length: 0))
                }
            },
            select: { range in
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            },
            blockCheckpoint: { [styling] lineStart in styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: self.currentSource(of: textView)) },
            behavior: configuration.editingBehavior, notePath: session.path.rawValue, capitalizesSentences: false)
    }
}

/// Text that arrives whole. AppKit asks the delegate about composed text once it is no longer
/// marked, about a paste, and about a selected letter that a menu changes, as if they were typed.
extension MarkdownMacTextView {
    /// Runs `insert`, whose text no math snippet takes for a key.
    func insertingFinishedText<Result>(_ insert: () -> Result) -> Result {
        guard let coordinator = delegate as? NativeMarkdownEditor.Coordinator else { return insert() }
        return coordinator.whileInsertingFinishedText(insert)
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        insertingFinishedText { super.readSelection(from: pasteboard, type: type) }
    }

    override func unmarkText() {
        guard hasMarkedText() else { return super.unmarkText() }
        insertingFinishedText { super.unmarkText() }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if typeBetweenPictures(string) { return }
        guard hasMarkedText() else { return super.insertText(string, replacementRange: replacementRange) }
        insertingFinishedText { super.insertText(string, replacementRange: replacementRange) }
    }

    // Edit > Transformations, a correction from Edit > Spelling and Grammar, and ⌃Y.
    override func uppercaseWord(_ sender: Any?) { insertingFinishedText { super.uppercaseWord(sender) } }
    override func lowercaseWord(_ sender: Any?) { insertingFinishedText { super.lowercaseWord(sender) } }
    override func capitalizeWord(_ sender: Any?) { insertingFinishedText { super.capitalizeWord(sender) } }
    override func changeSpelling(_ sender: Any?) { insertingFinishedText { super.changeSpelling(sender) } }
    override func yank(_ sender: Any?) { insertingFinishedText { super.yank(sender) } }
}
#endif
