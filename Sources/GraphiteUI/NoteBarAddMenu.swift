/**
 * File: NoteBarAddMenu.swift
 * --------------------------
 * Layer: UI
 * Description: The phone's Add button in the note's navigation bar, in every view: the keyboard bar's Add menu, whose
 *              entries add at the cursor, or at the note's end, switching a read note to editing; and what runs an Add
 *              entry from there or from a `/` list.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import SwiftUI
import Observation
import GraphiteCore

/// Add in the note's navigation bar on a phone: the same one-level menu as the keyboard bar's Add button
/// (`NoteAddMenuEntry.sections`), so photos, files, a scan, a link, a table or a drawing are one tap away in every view.
/// It shows in Reading, Live Preview and Source alike, so the view control beside it never moves when the view changes
/// (it came and went with the reading view before the iPhone review of 2026-12-02).
struct NoteBarAddMenu: View {
    let runner: NoteAddEntryRunner

    var body: some View {
        Menu {
            ForEach(Array(NoteAddMenuEntry.sections(for: runner.actions).enumerated()), id: \.offset) { _, entries in
                Section {
                    ForEach(entries, id: \.title) { entry in
                        Button(entry.title, systemImage: entry.systemImage) { runner.performFromNoteBar(entry) }
                    }
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .menuOrder(.fixed)
        .accessibilityHint("Adds photos, files, a scan, a link, a table, a base or a drawing at the cursor, or at the end of the note.")
    }
}

/// Where an entry of the navigation bar's Add menu adds.
enum NoteBarAddPlace: Equatable {
    /// At the cursor, as the keyboard bar's Add does: the note is being typed in, or the cursor was put in it.
    case cursor
    /// At the note's end, in the view it is in: written, but no cursor was put in it yet.
    case end
    /// At the note's end, after a switch from the reading view to editing.
    case endAfterSwitchingToEditing

    static func place(viewMode: NoteViewMode, isTyping: Bool, hasPlacedCursor: Bool) -> NoteBarAddPlace {
        guard viewMode != .reading else { return .endAfterSwitchingToEditing }
        return isTyping || hasPlacedCursor ? .cursor : .end
    }
}

/// Runs an entry of the phone's Add menu for one note, from a `/` list or the navigation bar: a
/// picker of the pane, or a link or a table inserted as the keyboard bar's Add inserts them.
@MainActor
struct NoteAddEntryRunner {
    let session: MarkdownSession
    /// The pane's pickers and drawing.
    let actions: EditorActions
    /// Runs an editing command on the note, as the pane's menus do.
    let run: (EditorCommand) -> Void
    /// The editing mode the reading view switches to.
    let editingMode: EditingMode

    func perform(_ entry: NoteAddMenuEntry) {
        entry.perform(actions: actions, insertLink: { run(.insertWikilink) }, insertTable: { [session] in
            session.insertBlockFromMenu(EditorContextMenuContent.tableBlock)
        }, insertBase: { [session] in
            session.insertBlockFromMenu(EditorContextMenuContent.baseBlock)
        })
    }

    /// From the navigation bar's Add, in any view (`NoteBarAddPlace`).
    func performFromNoteBar(_ entry: NoteAddMenuEntry) {
        #if canImport(UIKit)
        // While a table's cell is edited, the note's own cursor is where it was before: a link goes in the cell and
        // everything else below the table, as from the keyboard bar's Add.
        if let cell = session.blockViews.editedTableCell {
            if entry == .linkToNote, cell.text.runInCell(.insertWikilink) { return }
            cell.table.leaveTable(.after)
        }
        #endif
        switch NoteBarAddPlace.place(viewMode: session.viewMode, isTyping: session.isTyping, hasPlacedCursor: session.hasPlacedCursor) {
        case .endAfterSwitchingToEditing: performFromReadingView(entry)
        case .end: addAtTheEnd(entry)
        case .cursor:
            perform(entry)
            // The link's suggestions list the vault's notes under the keyboard's cursor.
            if entry == .linkToNote { session.startsEditingWhenShown = true }
        }
    }

    /// From the reading view, where no cursor shows: the note switches to editing with the cursor
    /// at its end, so what the entry adds lands there, where it can be changed at once, as an
    /// inserted template does.
    func performFromReadingView(_ entry: NoteAddMenuEntry) {
        session.viewMode = editingMode == .source ? .source : .livePreview
        addAtTheEnd(entry)
    }

    /// Adds at the note's end, the cursor there. A link starts on a line of its own, the keyboard up.
    private func addAtTheEnd(_ entry: NoteAddMenuEntry) {
        session.requestSelection(NSRange(location: (session.text as NSString).length, length: 0))
        guard entry == .linkToNote else { return perform(entry) }
        let linkEdit = Self.linkAtTheEndEdit(in: session.text as NSString)
        session.apply(linkEdit)
        // Between the brackets, where the new editor puts its cursor, rather than at the end asked for above.
        session.requestSelection(linkEdit.selectionAfter)
        session.startsEditingWhenShown = true
        // The empty link is taken back when its suggestions close with no note chosen, so nothing is left in the file.
        EmptyLinkCleanup(session: session, written: linkEdit.replacement).watch()
    }

    /// The edit that starts a link at the note's end, on a line of its own: `[[` and `]]` with the
    /// cursor between them, where the link suggestions open.
    nonisolated static func linkAtTheEndEdit(in source: NSString) -> MarkdownTextEdit {
        let needsLineBreak = source.length > FrontmatterLocator.length(in: source) && !NoteLineBreaks.endsWithLineBreak(source as String)
        let replacement = (needsLineBreak ? NoteLineBreaks.lineBreak(in: source as String) : "") + "[[]]"
        return MarkdownTextEdit(range: NSRange(location: source.length, length: 0), replacement: replacement,
                                selectionAfter: NSRange(location: source.length + (replacement as NSString).length - 2, length: 0))
    }
}

/// Takes back the empty `[[]]` the navigation bar's Link to Note wrote at the note's end once its link suggestions close
/// with no note chosen (Escape, a tap elsewhere): the brackets were written before the editor showed, and a person who
/// changed their mind would find them saved. It waits for the suggestions to open first, and removes the brackets only
/// while the note still ends with them as written.
@MainActor
final class EmptyLinkCleanup {
    private let session: MarkdownSession
    private let written: String
    private var hasShownLinkSuggestions = false

    init(session: MarkdownSession, written: String) {
        self.session = session
        self.written = written
    }

    /// Follows the note's suggestions until they close; the observation holds this object until then.
    func watch() {
        withObservationTracking { _ = session.completion.context } onChange: { [self] in
            Task { @MainActor in self.suggestionsDidChange() }
        }
    }

    private func suggestionsDidChange() {
        if case .link? = session.completion.context {
            hasShownLinkSuggestions = true
            return watch()
        }
        guard hasShownLinkSuggestions else { return watch() }
        if let removal = Self.removalEdit(of: written, in: session.text as NSString) { session.apply(removal) }
    }

    /// The edit that takes `written` off the end of `text`; nil when the note no longer ends with it, as when a note was
    /// chosen or the person typed after it.
    nonisolated static func removalEdit(of written: String, in text: NSString) -> MarkdownTextEdit? {
        let writtenLength = (written as NSString).length
        guard text.length >= writtenLength, text.substring(from: text.length - writtenLength) == written else { return nil }
        let range = NSRange(location: text.length - writtenLength, length: writtenLength)
        return MarkdownTextEdit(range: range, replacement: "", selectionAfter: NSRange(location: range.location, length: 0))
    }
}

extension SlashCommandSource.NoteMenus {
    /// The phone's `/` list: the Add menu's entries first, run by `runner`, and the Insert menu's
    /// items they stand in for left out.
    @MainActor mutating func listAddEntriesFirst(_ runner: NoteAddEntryRunner) {
        leadingEntries = { NoteAddMenuEntry.slashEntries(for: runner.actions) { entry in runner.perform(entry) } }
        leftOutMenuTitles = NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone
    }
}
