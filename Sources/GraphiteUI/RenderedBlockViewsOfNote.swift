/**
 * File: RenderedBlockViewsOfNote.swift
 * ------------------------------------
 * Layer: UI
 * Description: What a note's Live Preview block views hold for the note: their drafts and the table cell whose commands
 *              the command palette and the Edit menu offer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Observation
import SwiftUI

/// What a note's rendered blocks' views hold for the note, kept by its `MarkdownSession`.
@MainActor
@Observable
final class RenderedBlockViewsOfNote {
    /// Writes what rendered blocks' views hold back into the text, by the view that holds it:
    /// a table cell's draft waits for typing to pause, and a save right after the last key
    /// (quitting, closing the tab, leaving the app) must not go without those characters.
    @ObservationIgnored var draftCommits: [ObjectIdentifier: () -> Void] = [:]

    /// The note's pictures and PDFs not drawn yet, which a switch of its view waits for (`NoteViewArrival`).
    @ObservationIgnored let undrawnContent = UndrawnNoteContent()

    /// Writes what is typed in a property's field, by the property's name. A field writes its text only as it is
    /// left, and closing the tab, showing another file in it or quitting with a key takes no field's keyboard first.
    /// The tab's saves run these; autosave does not, which would write a value half typed.
    @ObservationIgnored private(set) var openFieldCommits: [String: @MainActor () -> Void] = [:]

    /// Nil once the property's field is left.
    func setOpenFieldCommit(_ commit: (@MainActor () -> Void)?, ofProperty key: String) {
        openFieldCommits[key] = commit
    }

    func commitOpenFields() {
        for commit in Array(openFieldCommits.values) { commit() }
    }

    /// The Live Preview table cell whose commands the command palette and the Edit menu offer
    /// (`TableCellCommandTarget`); nil once the note's own text takes the keyboard.
    private(set) var tableCellCommandTarget: TableCellCommandTarget?

    /// A table's cell began editing. Only another table's editor is a change, which the Edit menu follows.
    func takeTableCellCommands(_ target: TableCellCommandTarget) {
        guard tableCellCommandTarget?.editor !== target.editor else { return }
        tableCellCommandTarget = target
    }

    /// The note's text took the keyboard: the table commands go until a cell is edited again.
    func releaseTableCellCommands() {
        guard tableCellCommandTarget != nil else { return }
        tableCellCommandTarget = nil
    }
}

extension EnvironmentValues {
    /// Where the note's property rows leave what is typed in them (`openFieldCommits`).
    @Entry var noteBlockViews: RenderedBlockViewsOfNote? = nil
}
