/**
 * File: NoteReadingAddMenu.swift
 * ------------------------------
 * Layer: UI
 * Description: The phone's Add button in the reading view's navigation bar: the keyboard bar's Add menu, whose entries
 *              switch the note to editing and add at its end; and what runs an Add entry from there or from a `/` list.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import Observation
import GraphiteCore

/// Add while reading on a phone: the same one-level menu as the keyboard bar's Add button
/// (`NoteAddMenuEntry.sections`), so photos, files, a scan, a link, a table or a drawing are one
/// tap away without first switching to editing. Choosing an entry switches the note to editing,
/// with what it adds at the note's end.
struct NoteReadingAddMenu: View {
    let runner: NoteAddEntryRunner

    var body: some View {
        Menu {
            ForEach(Array(NoteAddMenuEntry.sections(for: runner.actions).enumerated()), id: \.offset) { _, entries in
                Section {
                    ForEach(entries, id: \.title) { entry in
                        Button(entry.title, systemImage: entry.systemImage) { runner.performFromReadingView(entry) }
                    }
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .menuOrder(.fixed)
        .accessibilityHint("Adds photos, files, a scan, a link, a table, a base or a drawing at the end of the note.")
    }
}

/// Runs an entry of the phone's Add menu for one note, from a `/` list or the reading view: a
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

    /// From the reading view, where no cursor shows: the note switches to editing with the cursor
    /// at its end, so what the entry adds lands there, where it can be changed at once, as an
    /// inserted template does. A link starts on a line of its own, the keyboard up.
    func performFromReadingView(_ entry: NoteAddMenuEntry) {
        session.viewMode = editingMode == .source ? .source : .livePreview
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
        let needsLineBreak = source.length > FrontmatterLocator.length(in: source) && !(source as String).hasSuffix("\n")
        let replacement = (needsLineBreak ? "\n" : "") + "[[]]"
        return MarkdownTextEdit(range: NSRange(location: source.length, length: 0), replacement: replacement,
                                selectionAfter: NSRange(location: source.length + (replacement as NSString).length - 2, length: 0))
    }
}

/// Takes back the empty `[[]]` the reading view's Link to Note wrote at the note's end once its link suggestions close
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
