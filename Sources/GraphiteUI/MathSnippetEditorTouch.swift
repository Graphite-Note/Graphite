/**
 * File: MathSnippetEditorTouch.swift
 * ----------------------------------
 * Layer: UI
 * Description: Math snippets in the iPad's and the iPhone's note editor: keys handed to `MathSnippetTyping` before UIKit
 *              types them.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Answers a text change about to be made with a snippet; false leaves it to the editor.
    /// Text being composed, and what Apple Pencil writes, are not typing.
    func typeMathSnippet(replacing range: NSRange, with replacement: String, in textView: UITextView) -> Bool {
        guard let library = actions.mathSnippets, textView.markedTextRange == nil, !isWritingWithScribble(in: textView) else { return false }
        return mathSnippetTyping.handleTyping(replacing: range, with: replacement, in: mathSnippetEditor(of: textView), library: library)
    }

    /// Answers a key that reaches the editor as a command: Shift-Tab, Shift-Return, the
    /// shortcuts of the snippets and the keyboard bar's Tab.
    func pressMathSnippetKey(of command: EditorCommand, in textView: UITextView) -> Bool {
        guard let library = actions.mathSnippets, let command = MathSnippetCommand(command), textView.markedTextRange == nil,
              !session.completion.isVisible else { return false }
        let editor = mathSnippetEditor(of: textView)
        if mathSnippetTyping.handle(command, in: editor, library: library) { return true }
        // The Tab key of the keyboard's bar types a tab where a hardware keyboard's would.
        guard command == .tab, textView.isFirstResponder else { return false }
        editor.type("\t")
        return true
    }

    /// The system says whether Apple Pencil is writing in a view only through an interaction
    /// of the app's own on it; a text view has none by itself.
    private func watchScribble(in textView: UITextView) {
        guard !textView.interactions.contains(where: { interaction in interaction is UIScribbleInteraction }) else { return }
        textView.addInteraction(UIScribbleInteraction(delegate: mathSnippetTyping.scribbleDelegate))
    }

    private func isWritingWithScribble(in textView: UITextView) -> Bool {
        textView.interactions.contains { interaction in (interaction as? UIScribbleInteraction)?.isHandlingWriting == true }
    }

    /// Colors the brackets of the formula at the cursor and shows its preview; called once the
    /// text and the cursor have settled after each key and each move of the cursor.
    func showMathFormulaHelp(in textView: UITextView) {
        guard actions.mathSnippets != nil || mathSnippetTyping.formulaHelp.isShowing else { return }
        if actions.mathSnippets != nil { watchScribble(in: textView) }
        let source = currentSource(of: textView), wasInFormula = mathSnippetTyping.formulaHelp.isInFormula
        mathSnippetTyping.formulaHelp.update(in: textView, source: source, library: actions.mathSnippets, configuration: configuration,
                                             macros: { [styling] formula, location in
            styling.textState.formulaDefinitions.known.macros(neededBy: formula, before: location)
        }) { [styling] lineStart in
            styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: source)
        }
        // In a formula at every key: the bar may be made only now, when a hardware keyboard is taken off.
        if mathSnippetTyping.formulaHelp.isInFormula || wasInFormula { updateKeyboardForMath(in: textView) }
    }

    func hideMathFormulaHelp(in textView: UITextView) {
        guard mathSnippetTyping.formulaHelp.isShowing else { return }
        mathSnippetTyping.formulaHelp.hide(in: textView)
        updateKeyboardForMath(in: textView)
    }

    /// A Tab key in the bar above the keyboard while the cursor is in a formula, and no
    /// autocorrection there, which would change a trigger before it is complete.
    private func updateKeyboardForMath(in textView: UITextView) {
        let isInFormula = mathSnippetTyping.formulaHelp.isInFormula, keyboardBar = textView.inputAccessoryView
        (keyboardBar as? PhoneKeyboardBar)?.showsTabKey = isInFormula
        (keyboardBar as? EditorKeyboardToolbar)?.showsTabKey = isInFormula
        updateKeyboardForCode(in: textView)
    }

    private func mathSnippetEditor(of textView: UITextView) -> MathSnippetEditor {
        MathSnippetEditor(
            text: { self.currentSource(of: textView) },
            selection: { textView.selectedRange },
            type: { typed in
                let range = textView.selectedRange
                let cursorAfter = NSRange(location: range.location + typed.utf16.count, length: 0)
                self.perform(MarkdownTextEdit(range: range, replacement: typed, selectionAfter: cursorAfter), in: textView, revealsSelection: false)
                textView.undoManager?.beginStepOfItsOwn()
            },
            perform: { edit in self.perform(edit, in: textView) },
            placeCursorOnUndo: { cursor in
                textView.undoManager?.registerUndo(withTarget: textView) { textView in
                    // UIKit selects the text an Undo brings back once every step of it has run, later than any of them.
                    DispatchQueue.main.async { [weak textView] in
                        guard let textView, textView.selectedRange.length > 0, NSMaxRange(textView.selectedRange) == cursor else { return }
                        textView.selectedRange = NSRange(location: cursor, length: 0)
                    }
                }
            },
            select: { range in
                textView.selectedRange = range
                self.keepSelectionVisible(in: textView)
            },
            blockCheckpoint: { [styling] lineStart in styling.blockCheckpoint(atLineStart: lineStart, in: textView, source: self.currentSource(of: textView)) },
            behavior: configuration.editingBehavior, notePath: session.path.rawValue, capitalizesSentences: textView.autocapitalizationType == .sentences)
    }
}
#endif
