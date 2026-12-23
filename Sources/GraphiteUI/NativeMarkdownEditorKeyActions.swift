/**
 * File: NativeMarkdownEditorKeyActions.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The iPhone's writing panels' keys in the note: Delete and Return as the keyboard types them, the cursor
 *              pad, selection mode's edges, Select Block, Select All and Copy; and what an editing command does while a
 *              table's cell has the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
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

    /// Runs a command while a table's cell inside the note has the keyboard. The note keeps the cursor it had before the
    /// cell was edited, often out of sight, and would be changed there. So formatting goes to the cell's text, the bin
    /// takes the table, and a command for whole lines, which a cell does not hold, does nothing. False leaves the command
    /// to the note: Find, Hide Keyboard, a panel's keys (which find the cell themselves), and a new block, which goes on
    /// the line below the table once the cell is left.
    func runInEditedTableCell(_ command: EditorCommand, in textView: UITextView) -> Bool {
        guard let cell = session.blockViews.editedTableCell else { return false }
        switch command {
        case .find, .findAndReplace, .dismissKeyboard, .key: return false
        case .attach, .draw, .insertTable, .insertBase, .insertCodeBlock, .insertCallout, .insertMathBlock, .insertEmbedBlock:
            cell.table.leaveTable(.after)
            return false
        case .undo: _ = cell.text.perform(.undo)
        case .redo: _ = cell.text.perform(.redo)
        case .tableCell(let tableCommand): cell.table.perform(tableCommand)
        case .deleteBlock: deleteTable(of: cell.table, in: textView)
        case .deleteSelection: if cell.text.selectedRange.length > 0 { cell.text.deleteBackward() }
        default: cell.text.runInCell(command)
        }
        return true
    }

    /// Deletes the edited table and leaves the note's cursor in its place. The note takes the keyboard first, while the
    /// cell's editor is still in it: one taken away with its table is not heard to end, and the bar kept the block button
    /// lit for a pad that was gone, and the keyboard went down.
    private func deleteTable(of table: LivePreviewTableEditor, in textView: UITextView) {
        let location = styling.renderedBlocks.locationEditedInItsView(by: ObjectIdentifier(table))
        (textView as? MarkdownTextView)?.beginEditing()
        table.deleteTable()
        guard let location, location <= textView.textStorage.length else { return }
        textView.selectedRange = NSRange(location: location, length: 0)
    }

    /// Runs one of the pane's actions that adds to the note at its cursor (a picture, a drawing, a template), below the
    /// table while one of its cells is edited.
    func runBesideEditedTable(_ paneAction: (EditorActions) -> (() -> Void)?) {
        session.blockViews.editedTableCell?.table.leaveTable(.after)
        paneAction(actions)?()
    }

    private func select(_ range: NSRange, in textView: UITextView) {
        guard range != textView.selectedRange, NSMaxRange(range) <= textView.textStorage.length else { return }
        textView.selectedRange = range
        if textView is MarkdownTextView { keepSelectionVisible(in: textView) }
    }
}
#endif
