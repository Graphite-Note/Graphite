/**
 * File: MarkdownSessionHistory.swift
 * ----------------------------------
 * Layer: UI
 * Description: Every change of an open note's text goes into the note's one history of Undo on the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation

extension MarkdownSession {
    /// Called with each new text this place gave the note, and not in the places that take it over from here, so a change is in
    /// the history once.
    func recordInHistory(changeFrom oldText: String) {
        #if os(iOS)
        guard !history.isTakingStep, let change = NoteTextChange(from: oldText as NSString, to: text as NSString) else { return }
        guard let changeWithoutEditor = stepsMadeElsewhere.changeWithoutEditor else { return history.record(change, madeBy: editOfEditor) }
        switch changeWithoutEditor.change {
        case .edit: history.record(change, madeBy: nil, named: changeWithoutEditor.actionName)
        case .undo: history.follow(.undo, madeOf: change, named: changeWithoutEditor.actionName)
        case .redo: history.follow(.redo, madeOf: change, named: changeWithoutEditor.actionName)
        }
        #endif
    }

    /// Undo and Redo look at the history again in every place of the note.
    func refreshUndoAvailability() {
        #if os(iOS)
        for session in [self] + siblings { session.undoAvailability.refresh() }
        #endif
    }
}
