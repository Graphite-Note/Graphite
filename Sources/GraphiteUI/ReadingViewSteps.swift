/**
 * File: ReadingViewSteps.swift
 * ----------------------------
 * Layer: UI
 * Description: What was changed in a note while it was read, a ticked task or a highlight, for the window's Undo and Redo.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// The changes made in the reading view of a note since its text was last changed anywhere else. They are the newest steps of
/// the note's one history, which its editors take in as well (`NoteStepsMadeElsewhere`), and the reading view has no history
/// where the keyboard is: Edit › Undo and ⌘Z took back the last file renamed, moved or deleted instead of the tick just made.
@MainActor
final class ReadingViewSteps {
    let inWindow = StepsInWindowHistory()
    private var isMakingChange = false

    func make(_ insertion: EditorInsertion, at range: NSRange, in session: MarkdownSession) {
        let actionName = insertion.actionName ?? "Change “\(session.path.stem)”"
        let change = NoteTextChange(range: range, replacedText: (session.text as NSString).substring(with: range), replacement: insertion.text)
        guard !change.replacement.isExactly(change.replacedText) else { return }
        make(change, as: .edit(NoteUndoStep()), named: actionName, in: session)
        inWindow.add(StepsInWindowHistory.Step(name: actionName) { [weak self, weak session] isUndo in
            guard let self, let session else { return false }
            make(isUndo ? change.reversed : change, as: isUndo ? .undo : .redo, named: actionName, in: session)
            return true
        })
    }

    private func make(_ change: NoteTextChange, as historyChange: NoteStepsMadeElsewhere.Change, named actionName: String, in session: MarkdownSession) {
        isMakingChange = true
        session.stepsMadeElsewhere.changeWithoutEditor = (historyChange, actionName)
        session.takeTextMadeElsewhere((session.text as NSString).replacingCharacters(in: change.range, with: change.replacement))
        session.stepsMadeElsewhere.changeWithoutEditor = nil
        isMakingChange = false
    }

    /// The note's text changed. After a change from anywhere else the steps here are no longer the note's newest.
    func noteTextChanged() {
        guard !isMakingChange else { return }
        inWindow.removeAll()
    }
}
