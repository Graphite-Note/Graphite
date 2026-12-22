/**
 * File: WorkspaceNoteKeyboard.swift
 * ---------------------------------
 * Layer: UI
 * Description: The Mac's keyboard given to the note of a tab chosen by its tab, a key or the quick switcher.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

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
        guard let path = activeTab.path else { return }
        let document = document(for: activeTab.id)
        guard document.loadedPath == path else {
            document.wantsKeyboardOnceLoaded = true
            return
        }
        document.wantsKeyboardOnceLoaded = false
        // A find asked for has the keyboard in its bar.
        guard let session = document.markdownSession, session.viewMode != .reading, session.findRequest == nil else { return }
        session.startsEditingWhenShown = true
        #endif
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
        guard layout.activeTab.id == tabID, document(for: tabID).wantsKeyboardOnceLoaded else { return }
        returnKeyboardToActiveNote()
    }

    /// Another tab came in front before this one's note took the keyboard: it no longer asks for it.
    func forgetKeyboardRequest(ofTab tabID: UUID) {
        guard let document = tabDocuments[tabID] else { return }
        document.wantsKeyboardOnceLoaded = false
        if let session = document.markdownSession, session.startsEditingWhenShown { session.startsEditingWhenShown = false }
    }
}
