/**
 * File: WorkspaceNoteKeyboard.swift
 * ---------------------------------
 * Layer: UI
 * Description: The Mac's keyboard given to the note of a tab chosen by its tab, a key, a command or the quick switcher,
 *              and to the file that comes in front of the note typed in.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
#else
import Foundation
#endif
import GraphiteCore

extension WorkspaceModel {
    /// Shows a tab chosen in the row of tabs or in a list of them, and gives its note the keyboard, as Safari and Xcode
    /// give it to a tab's page: also for the tab in front, whose tab was clicked while the sidebar had the keyboard.
    func chooseTab(_ tabID: UUID) {
        openDocumentChoiceCount += 1
        activateTab(tabID)
        returnKeyboardToActiveNote()
    }

    /// On the Mac, gives the keyboard to the note in front: its editor takes it once it is shown, so typing goes on where
    /// the note was left. A note in reading view has no cursor and is left alone, as is a touch screen, whose keyboard
    /// would rise unasked. Not for a file opened from the file tree, which keeps the arrow keys.
    func returnKeyboardToActiveNote() {
        #if os(macOS)
        let activeTab = layout.activeTab
        guard let path = activeTab.path else { return takeKeyboardFromNotesNotInFront() }
        let document = document(for: activeTab.id)
        guard document.loadedPath == path else {
            document.wantsKeyboardOnceLoaded = true
            document.fieldTypedInAsKeyboardWasWanted = fieldTypedIn
            return
        }
        document.wantsKeyboardOnceLoaded = false
        // A find asked for has the keyboard in its bar.
        guard let session = document.markdownSession, session.viewMode != .reading else { return takeKeyboardFromNotesNotInFront() }
        guard session.findRequest == nil else { return }
        session.startsEditingWhenShown = true
        #endif
    }

    #if os(macOS)
    /// What is in front has no text to type in: the note on the other side of the split lets go of the keyboard, or words
    /// typed next went into it.
    private func takeKeyboardFromNotesNotInFront() {
        PaletteKeyboardReturnView.forgetNotesWithKeyboard(where: isOpenHere)
        if let noteText = noteTextWithKeyboard { noteText.window?.makeFirstResponder(nil) }
    }

    /// Whether `noteText` shows a note of this window. Another window may be in front by the time a file is loaded here, and
    /// the note in it keeps the keyboard.
    private func isOpenHere(_ noteText: MarkdownMacTextView) -> Bool {
        guard let session = noteText.keyCommandOwner?.session else { return false }
        return tabDocuments.values.contains { document in document.markdownSession === session }
    }

    /// The text of this window's note that has the window's keyboard, itself or by a field in it such as a table's cell.
    private var noteTextWithKeyboard: MarkdownMacTextView? {
        (NSApp?.windows ?? []).lazy.compactMap { window in PaletteKeyboardReturnView.noteText(with: window.firstResponder) }.first(where: isOpenHere)
    }

    /// A click anywhere on a side brings it in front. Text and a PDF take the keyboard as they are clicked; a reading view, a
    /// picture, a canvas or an empty tab does not, and the words typed next went into the note on the side left. That note
    /// lets go of the keyboard. The note clicked, on a checkbox or a picture in it, takes it once a field the click opened
    /// had its turn.
    func focusClickedSide(_ groupID: UUID) {
        focusGroup(groupID)
        guard let noteText = noteTextWithKeyboard, let window = noteText.window else { return }
        guard noteText.keyCommandOwner?.session !== document(for: layout.activeTab.id).markdownSession else { return }
        window.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, window.firstResponder === window else { return }
            self?.returnKeyboardToActiveNote()
        }
    }
    #endif

    #if os(macOS)
    /// The note typed in as a file is asked for, and the tab it is in.
    struct NoteTypedIn {
        weak var noteText: MarkdownMacTextView?
        weak var session: MarkdownSession?
        weak var window: NSWindow?
        let tabID: UUID
    }

    /// Nil while the file tree, a field or nothing in this window has the keyboard.
    var noteTypedIn: NoteTypedIn? {
        noteTextWithKeyboard.map { noteText in
            NoteTypedIn(noteText: noteText, session: noteText.keyCommandOwner?.session, window: noteText.window, tabID: layout.activeTab.id)
        }
    }

    /// A file came in front of the note that was typed in, from one of its links, a right-click menu or a list: it takes the
    /// keyboard. The words typed next went into the note on the side left, or nowhere. A field clicked meanwhile keeps it.
    func passKeyboardOn(from noteTypedIn: NoteTypedIn?) {
        guard let noteTypedIn, let window = noteTypedIn.window else { return }
        let activeTabID = layout.activeTab.id
        guard activeTabID != noteTypedIn.tabID || document(for: activeTabID).markdownSession !== noteTypedIn.session else { return }
        let textWithKeyboard = PaletteKeyboardReturnView.noteText(with: window.firstResponder)
        guard window.firstResponder === window || textWithKeyboard.map({ noteText in noteText === noteTypedIn.noteText }) == true else { return }
        returnKeyboardToActiveNote()
    }
    #endif

    /// Edit › Undo takes a deletion or a move back only while no note has the Mac's keyboard, as notes have an Undo of their
    /// own. A right-click leaves it with the note being typed in: ⌘Z then took back typing, and the file stayed in the trash.
    func takeKeyboardFromNote(forUndoOf action: VaultEntryAction) {
        #if os(macOS)
        guard action == .delete || action == .moveTo, let noteText = noteTextWithKeyboard else { return }
        noteText.window?.makeFirstResponder(nil)
        #endif
    }

    /// Goes to the other side of the split, whose note takes the keyboard.
    func focusOtherSide() {
        guard let otherSide = layout.otherGroup(than: layout.focusedGroupID) else { return }
        focusGroup(otherSide.id)
        returnKeyboardToActiveNote()
    }

    /// Shows the note in front in another view, from the menu bar or the command palette. An editor it brings takes the Mac's
    /// keyboard: the one before it, or the reading view, went with it.
    func showNote(_ session: MarkdownSession, in viewMode: NoteViewMode) {
        session.viewMode = viewMode
        returnKeyboardToActiveNote()
    }

    /// The text field being typed in, in the window in front.
    var fieldTypedIn: AnyObject? {
        #if os(macOS)
        NSApp?.keyWindow.flatMap(PaletteKeyboardReturnView.fieldWithKeyboard(in:))
        #else
        nil
        #endif
    }

    /// Gives the note in front the keyboard after a command that may wait for a file, as for one still in iCloud: not when a
    /// field was clicked meanwhile, as a file's name in the sidebar, which would lose what is typed in it.
    /// - Parameter fieldBefore: The `fieldTypedIn` as the command began, such as the quick switcher's.
    func returnKeyboardToActiveNote(unlessTypingLeft fieldBefore: AnyObject?) {
        if let fieldTypedIn, fieldTypedIn !== fieldBefore { return }
        returnKeyboardToActiveNote()
    }

    /// Runs a command that may wait for a file, then gives the note in front the keyboard unless a field was clicked meanwhile.
    func returnKeyboardToActiveNote(after command: () async -> Void) async {
        let fieldBefore = fieldTypedIn
        await command()
        returnKeyboardToActiveNote(unlessTypingLeft: fieldBefore)
    }

    /// The daily note a command asked for, ready to type in.
    func openDailyNoteToType() async {
        await returnKeyboardToActiveNote { await openDailyNote() }
    }

    /// The daily note before or after the one in front, ready to type in.
    func openAdjacentDailyNoteToType(forward: Bool) async {
        await returnKeyboardToActiveNote { await openAdjacentDailyNote(forward: forward) }
    }

    /// Duplicates the file in front, whose copy takes its place, and the keyboard with it.
    func duplicateFileInFront(_ path: VaultPath) async {
        await returnKeyboardToActiveNote { await duplicate(path) }
    }

    func activateNeighborTab(forward: Bool) {
        let previousTabID = layout.activeTab.id
        layout.activateNeighborTab(forward: forward)
        activeTabWasChosen(insteadOf: previousTabID)
    }

    func activateTab(atPosition position: Int) {
        openDocumentChoiceCount += 1
        let previousTabID = layout.activeTab.id
        layout.activateTab(atPosition: position)
        activeTabWasChosen(insteadOf: previousTabID)
    }

    /// A key or a menu chose the tab in front: the tab it replaced is saved, and its note takes the Mac's keyboard.
    func activeTabWasChosen(insteadOf previousTabID: UUID) {
        guard layout.activeTab.id != previousTabID else { return }
        forgetKeyboardRequest(ofTab: previousTabID)
        saveInBackground(previousTabID)
        returnKeyboardToActiveNote()
    }

    /// A tab's file was loaded: its note takes the keyboard if the tab was chosen before that.
    func giveKeyboardAfterLoading(tabID: UUID) {
        let document = document(for: tabID)
        guard layout.activeTab.id == tabID, document.wantsKeyboardOnceLoaded else { return }
        document.wantsKeyboardOnceLoaded = false
        returnKeyboardToActiveNote(unlessTypingLeft: document.fieldTypedInAsKeyboardWasWanted)
    }

    /// Another tab came in front before this one's note took the keyboard: it no longer asks for it.
    func forgetKeyboardRequest(ofTab tabID: UUID) {
        guard let document = tabDocuments[tabID] else { return }
        document.wantsKeyboardOnceLoaded = false
        if let session = document.markdownSession, session.startsEditingWhenShown { session.startsEditingWhenShown = false }
    }
}
