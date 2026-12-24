/**
 * File: MacEditorUndoSelection.swift
 * ----------------------------------
 * Layer: UI
 * Description: Undo and Redo of an editing command on the Mac give back the selection the note had before and after it, and any
 *              other Undo and Redo go to what they changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit

/// The selections around one command's edit. By itself AppKit leaves the cursor at the end of the text an Undo or a Redo
/// put back: for an edit that reaches further than the place it was made at (Return in a numbered list also counts the
/// items below, a footnote's definition stands at the note's end) that was far away, with the view scrolled there.
@MainActor
final class MacEditorUndoSelection {
    private enum Moment { case beforeEdit, afterEdit }

    private weak var textView: NSTextView?
    private weak var undoManager: MacEditorUndoManager?
    private let selectionBefore: [NSValue]
    private var selectionAfter: [NSValue] = []
    /// Whether the edit was made where the cursor was. The cursor of an edit made elsewhere, as with a block's handle, is
    /// put back without scrolling away from what changed.
    private let wasMadeAtCursor: Bool
    /// Where the view was scrolled to as the Undo or Redo under way began.
    private var scrollPlace: NSPoint?

    private init(textView: NSTextView, undoManager: MacEditorUndoManager, editedRange: NSRange) {
        self.textView = textView
        self.undoManager = undoManager
        selectionBefore = textView.selectedRanges
        let cursor = textView.selectedRange()
        wasMadeAtCursor = cursor.location <= NSMaxRange(editedRange) && NSMaxRange(cursor) >= editedRange.location
    }

    /// Runs `change`, which edits the text through `textView` and selects what the command leaves selected, as one step of
    /// Undo with the selections around it. `change` answers false when the edit was refused: nothing is recorded then.
    static func recording(in textView: NSTextView, undoManager: MacEditorUndoManager, editedRange: NSRange, _ change: () -> Bool) {
        let undoSelection = MacEditorUndoSelection(textView: textView, undoManager: undoManager, editedRange: editedRange)
        textView.breakUndoCoalescing()
        // Undo runs a step's actions last to first and Redo first to last, so the one recorded before the text's own runs
        // after it in an Undo, and the one recorded after it runs after it in a Redo.
        undoSelection.register(.beforeEdit)
        guard change() else { return undoManager.removeAllActions(withTarget: undoSelection) }
        undoSelection.selectionAfter = textView.selectedRanges
        undoSelection.register(.afterEdit)
    }

    private func register(_ moment: Moment) {
        // The manager does not keep its targets; the action does.
        undoManager?.registerUndo(withTarget: self) { [self] _ in reach(moment) }
    }

    /// One of the two actions of the step: the first to run notes the view's place, the last puts the selection back.
    private func reach(_ moment: Moment) {
        let isLastAction = undoManager?.isUndoing == (moment == .beforeEdit)
        if isLastAction { select(moment == .beforeEdit ? selectionBefore : selectionAfter) } else { scrollPlace = textView?.visibleRect.origin }
        register(moment)
    }

    private func select(_ selection: [NSValue]) {
        guard let textView, let textLength = textView.textStorage?.length, !selection.isEmpty,
              selection.allSatisfy({ range in NSMaxRange(range.rangeValue) <= textLength }) else { return }
        undoManager?.leavesCursorToEditor = false
        textView.selectedRanges = selection
        guard wasMadeAtCursor else { return }
        // AppKit has scrolled to the end of the text it changed.
        if let scrollPlace { textView.scroll(scrollPlace) }
        textView.scrollRangeToVisible(textView.selectedRange())
    }
}

/// A note's own history on the Mac, which tells whether the cursor is still to be taken to what an Undo or a Redo changed.
final class MacEditorUndoManager: UndoManager {
    /// From an Undo or a Redo that put no selection back itself until the editor has taken in its text.
    var leavesCursorToEditor = false

    override func undo() {
        leavesCursorToEditor = true
        super.undo()
    }

    override func redo() {
        leavesCursorToEditor = true
        super.redo()
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Takes the cursor to the text an Undo or a Redo changed, as Obsidian does. AppKit leaves it where the person had
    /// clicked since: the text changed out of sight, and nothing seemed to happen. A drawn table is only scrolled to, as
    /// the cursor in it would show its source. A folded section it lies in opens.
    func goToTextPutBack(at editedRange: NSRange, in textView: NSTextView) {
        guard noteUndoManager.leavesCursorToEditor else { return }
        noteUndoManager.leavesCursorToEditor = false
        let selection = textView.selectedRange(), end = NSMaxRange(editedRange)
        guard textView.window?.firstResponder === textView, end <= (textView.textStorage?.length ?? 0) else { return }
        unfoldSections(hiding: end, in: textView)
        guard selection.location > end || NSMaxRange(selection) < editedRange.location else { return textView.scrollRangeToVisible(selection) }
        let isInDrawnTable = concealedEntries(in: textView).contains { entry in
            entry.block.kind == .table && entry.range.location <= end && end <= NSMaxRange(entry.range)
        }
        if !isInDrawnTable {
            styling.forgetVisitedCodeBlock()
            textView.setSelectedRange(NSRange(location: end, length: 0))
        }
        textView.scrollRangeToVisible(NSRange(location: end, length: 0))
    }
}
#endif
