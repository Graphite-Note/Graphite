/**
 * File: NativeMarkdownEditorTouchHistory.swift
 * --------------------------------------------
 * Layer: UI
 * Description: The iPad's and the iPhone's note editor and the note's one history: what it changes is recorded there, and Undo
 *              and Redo asked here take its steps back and make them again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if canImport(UIKit)
import UIKit

extension NativeMarkdownEditor.Coordinator {
    /// The system asks the text view for Undo and Redo; they are the note's.
    func connectHistory(of textView: MarkdownTextView) {
        textView.noteUndoManager.history = { [weak self] in self?.session.history }
        textView.noteUndoManager.takeStep = { [weak self, weak textView] direction in
            guard let self, let textView else { return }
            takeHistoryStep(direction, in: textView)
        }
        textView.noteUndoManager.historyAroundNote = { [weak textView] in textView?.next?.undoManager }
        selectionBeforeEdit = textView.selectedRange
    }

    /// Gives the session the editor's text, the change being a step of the history or a part of the newest one.
    /// - Parameter kind: Nil when `newText` also holds what was changed elsewhere, so the cursor is no place in it.
    func giveSession(_ newText: String, of textView: UITextView, as kind: NoteHistory.Edit.Kind?) {
        session.editOfEditor = kind.map { kind in
            NoteHistory.Edit(place: ObjectIdentifier(session), kind: isMakingCommand ? .command : kind,
                             selectionBefore: selectionBeforeEdit, selectionAfter: textView.selectedRange)
        }
        session.text = newText
        session.editOfEditor = nil
        selectionBeforeEdit = textView.selectedRange
        (textView as? MarkdownTextView)?.noteUndoManager.historyDidChange()
    }

    /// Follows the cursor for the history: where a command leaves it, and where the next change starts from. Reported during an
    /// edit, it is a place in a text the session does not have yet.
    func noteSelectionForUndo(of textView: UITextView) {
        guard hasSettledText, !isApplyingInsertion, !isPerformingEdit, textView.selectedRange != selectionBeforeEdit else { return }
        if isMakingCommand { session.history.newestStepEnded(at: textView.selectedRange, in: ObjectIdentifier(session)) }
        selectionBeforeEdit = textView.selectedRange
    }

    /// Takes the next step of the note's history in this editor, whichever place of the note made it. The other places take
    /// the new text over from the session and keep their cursor.
    private func takeHistoryStep(_ direction: NoteHistory.Direction, in textView: MarkdownTextView) {
        guard session.isEditorAttached else { return }
        // What an input method composes is in the note already, and is what the first Undo takes back.
        if textView.markedTextRange != nil { textView.unmarkText() }
        if !hasSettledText || !(currentSource(of: textView) as String).isExactly(lastSynchronizedText) { textViewDidChange(textView) }
        _ = applyPendingInsertions(to: textView)
        if !session.text.isExactly(lastSynchronizedText) { replaceText(with: session.text, in: textView) }
        session.history.take(direction) { step in
            let changes = step.changes(taking: direction)
            guard let expectedText = NoteTextChange.text(after: changes, in: session.text) else { return false }
            make(changes, leavingCursorAt: direction == .undo ? step.selectionBefore : step.selectionAfter, in: textView)
            return session.text.isExactly(expectedText)
        }
        session.refreshUndoAvailability()
    }
}
#endif
