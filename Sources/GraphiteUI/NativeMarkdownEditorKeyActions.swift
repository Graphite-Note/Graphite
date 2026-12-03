/**
 * File: NativeMarkdownEditorKeyActions.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The iPhone's writing panels' keys in the note: Delete and Return as the keyboard types them, the cursor
 *              pad, selection mode's edges, Select Block, Select All and Copy.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Runs a panel's key. Delete and Return go through the text view, so they make the keyboard's own edits (a list
    /// continued, a pair of brackets removed) and undo steps; a move sets the selection the pure functions of
    /// `MarkdownSelectionEditing` decide, and keeps it in sight.
    /// While a table cell's editor inside the note has the keyboard, the keys act in that cell.
    func run(_ keyAction: EditorKeyAction, in noteTextView: UITextView) {
        let textView = (noteTextView as? MarkdownTextView)?.keyboardPanelTarget ?? noteTextView
        let source = textView === noteTextView ? currentSource(of: textView) : textView.text as NSString
        let selection = textView.selectedRange
        switch keyAction {
        case .deleteBackward: textView.deleteBackward()
        case .newLine: textView.insertText("\n")
        case .copySelection: textView.copy(nil)
        case .moveCursor(let direction): select(MarkdownEditing.cursor(moved: direction, from: selection, in: source), in: textView)
        case .moveSelectionEdge(let edge, let direction):
            select(MarkdownEditing.selection(movingEdge: edge, direction, of: selection, in: source), in: textView)
        case .selectBlock: select(MarkdownEditing.blockRange(at: selection.location, in: source), in: textView)
        case .selectAll: select(NSRange(location: 0, length: source.length), in: textView)
        }
    }

    private func select(_ range: NSRange, in textView: UITextView) {
        guard range != textView.selectedRange, NSMaxRange(range) <= textView.textStorage.length else { return }
        textView.selectedRange = range
        if textView is MarkdownTextView { keepSelectionVisible(in: textView) }
    }
}
#endif
