/**
 * File: WorkspaceSameFileOnBothSides.swift
 * ----------------------------------------
 * Layer: UI
 * Description: A note or PDF shown on both sides of a split: which tab opening a file goes to, the one session two tabs
 *              of a PDF share, and Split Right carrying the focused file to the new side.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// A file shows at most once on each side of the split (`TabLayout`). A note or a PDF can show on both: two views of
/// one open document, one text for a note (`OpenNoteFiles`) and one `PDFSession` for a PDF, each side at a place of its
/// own (`PDFSessionViewer`). Other files keep one tab per window, as their editors keep a copy of the file each and could
/// save over each other (Docs/Same-file-on-both-sides-todo.md, decision 3).
extension WorkspaceModel {
    /// The open note with this path, in whichever tab it is. A note in several tabs has a session, and a cursor, in each: the
    /// one in front is taken, then one shown on the other side, before one behind another tab.
    func openMarkdownSession(at path: VaultPath) -> MarkdownSession? {
        let openNotes = tabDocuments.filter { _, document in document.markdownSession?.path == path }
        guard openNotes.count > 1 else { return openNotes.values.first?.markdownSession }
        let tabIDs = [layout.activeTab.id] + layout.groups.map(\.activeTabID) + layout.allTabs.map(\.id)
        return tabIDs.lazy.compactMap { tabID in openNotes[tabID] }.first?.markdownSession
    }

    /// Whether a tab of this window has this very session: with its note on both sides of a split, what was asked for on one
    /// side belongs there and not at the other side's cursor.
    func isOpenHere(_ session: MarkdownSession) -> Bool {
        tabDocuments.values.contains { document in document.markdownSession === session }
    }

    /// Whether the file can show on both sides at once: a note or a PDF.
    nonisolated static func opensOnBothSides(_ path: VaultPath) -> Bool { TabLayout.opensOnBothSides(path) }

    /// The tab, other than `tabID`, where `path` already shows and that opening it in `tabID` gives way to: one on the
    /// same side, or one anywhere for a file that cannot show on both sides.
    func tabAlreadyShowing(_ path: VaultPath, besides tabID: UUID) -> UUID? {
        let otherTabIDs = layout.tabIDs(showing: path).filter { otherTabID in otherTabID != tabID }
        guard Self.opensOnBothSides(path), let groupID = layout.group(containing: tabID)?.id else { return otherTabIDs.first }
        return otherTabIDs.first { otherTabID in layout.group(containing: otherTabID)?.id == groupID }
    }

    /// The tab that already shows `path` and that opening it with `placement` goes to; nil when it opens in a tab of
    /// its own. The side it opens on goes to its own tab of the file. A note or PDF the other side shows opens again
    /// when asked for on the other side, into a new tab, or into an empty tab (as after Split Right); a link's tap
    /// (`takesFocus` false) and a choice into a full tab still go to the side that shows it.
    func tabAlreadyShowing(_ path: VaultPath, placement: TabPlacement, takesFocus: Bool) -> UUID? {
        guard let anyTabID = layout.tabID(showing: path) else { return nil }
        guard Self.opensOnBothSides(path) else { return anyTabID }
        switch placement {
        case .otherGroup:
            // Not split yet: the new side shows it, as Split Right then opening it there would.
            guard let otherGroup = layout.otherGroup(than: layout.focusedGroupID) else { return nil }
            return layout.tabID(showing: path, inGroup: otherGroup.id)
        case .newTab:
            return layout.tabID(showing: path, inGroup: layout.focusedGroupID)
        case .currentTab:
            if let tabHere = layout.tabID(showing: path, inGroup: layout.focusedGroupID) { return tabHere }
            return takesFocus && isEmpty(layout.activeTab) ? nil : anyTabID
        case .besideTab, .newWindow:
            return anyTabID
        }
    }

    /// A tab that shows nothing: no file, no core view, no plugin's view.
    private func isEmpty(_ tab: WorkspaceTab) -> Bool {
        tab.path == nil && tab.coreView == nil && tabDocuments[tab.id]?.pluginViewIdentifier == nil
    }

    /// The tab other than `tabID` that keeps `path` when both opened it: a tab of the same side, or for a file that
    /// cannot show twice (`showsTwice` false: a drawing, a canvas, a note too large to edit) a tab of either side.
    func tabKeeping(_ path: VaultPath, insteadOf tabID: UUID, showsTwice: Bool) -> UUID? {
        showsTwice ? tabAlreadyShowing(path, besides: tabID) : layout.tabIDs(showing: path).first { otherTabID in otherTabID != tabID }
    }

    /// The PDF session another tab has open for `path`, for a second tab to share rather than read the file again: a
    /// second session of the file would save over the first. The tab's viewer is prepared at `pageIndex`, a page a link
    /// asked for; without one it starts at the place of the side in use.
    func pdfSessionOfAnotherTab(showing path: VaultPath, besides document: TabDocument, atPage pageIndex: Int? = nil) -> PDFSession? {
        let session = tabDocuments.values.first { otherDocument in
            otherDocument !== document && otherDocument.loadedPath == path && otherDocument.pdfSession != nil
        }?.pdfSession
        // A PDF another tab replaced and keeps for showing again is a separate session of the same file.
        if let session {
            for otherDocument in tabDocuments.values where otherDocument.replacedPDF?.path == path && otherDocument.replacedPDF?.session !== session {
                otherDocument.replacedPDF = nil
            }
            if let pageIndex { session.prepare(document.pdfViewer, at: PDFPagePlace(pageIndex: pageIndex, fractionFromTop: 0)) }
        }
        return session
    }

    /// The session a tab that has just read the PDF at `path` shows: another tab's, when that one opened it meanwhile, at
    /// the place this tab's reading came to. Both sides read the PDF at once when a split with it on both sides comes
    /// back at launch, and each found no session of another tab before reading; two sessions would share no edits and
    /// save over each other.
    func pdfSessionToShow(insteadOf openedSession: PDFSession, at path: VaultPath, in document: TabDocument) -> PDFSession {
        guard let sharedSession = pdfSessionOfAnotherTab(showing: path, besides: document), sharedSession !== openedSession else {
            return openedSession
        }
        sharedSession.prepare(document.pdfViewer,
                              at: openedSession.keptPlace ?? PDFPagePlace(pageIndex: openedSession.currentPageIndex, fractionFromTop: 0))
        return sharedSession
    }

    /// The PDF sessions open in the window's tabs, each once: a PDF on both sides is one session in two tabs.
    var openPDFSessions: [PDFSession] {
        var sessions: [PDFSession] = []
        for session in tabDocuments.values.compactMap(\.pdfSession) where !sessions.contains(where: { shown in shown === session }) {
            sessions.append(session)
        }
        return sessions
    }

    /// The PDFs of the window with changes their files do not have, each session once: those of its tabs, and those
    /// embedded in notes.
    var pdfSessionsWithUnsavedChanges: [PDFSession] {
        let tabSessions = openPDFSessions
        return tabSessions.filter(\.hasUnsavedChanges) + embeddedPDFSessions.sessionsWithUnsavedChanges().filter { session in
            !tabSessions.contains { tabSession in tabSession === session }
        }
    }

    /// The tabs whose document holds `session`.
    func documents(holding session: PDFSession) -> [TabDocument] {
        tabDocuments.values.filter { document in document.pdfSession === session }
    }

    /// A tab moved to the side that already shows its file takes the place of that side's tab of it, so a file still
    /// shows once on each side. Both show one open document (one text, one PDF session), so nothing unsaved goes. Where one of
    /// the two was pinned, the one left is.
    func closeOtherTabsOfItsSide(showingTheFileOf tabID: UUID) {
        guard let path = layout.tab(withID: tabID)?.path, let groupID = layout.group(containing: tabID)?.id else { return }
        let duplicateTabIDs = layout.tabIDs(showing: path).filter { otherTabID in
            otherTabID != tabID && layout.group(containing: otherTabID)?.id == groupID
        }
        guard !duplicateTabIDs.isEmpty else { return }
        if duplicateTabIDs.contains(where: { duplicateTabID in layout.tab(withID: duplicateTabID)?.isPinned == true }) {
            layout.setPinned(true, tabID: tabID)
        }
        for duplicateTabID in duplicateTabIDs { layout.closeTab(duplicateTabID) }
        removeTabDocuments(duplicateTabIDs)
        layout.focus(tabID: tabID)
    }

    /// Puts `replacement`, the PDF read again, in every tab that held `session`, each side at the place and zoom it showed.
    func replace(_ session: PDFSession, with replacement: PDFSession) {
        for document in documents(holding: session) {
            if document.pdfViewer.shownSession === session {
                let place = document.pdfViewer.placeToRemember()
                let zoom = document.pdfViewer.view.map(PDFViewZoom.init(of:))
                if place.pageIndex < replacement.pageCount {
                    replacement.prepare(document.pdfViewer, at: place)
                    document.pdfViewer.keptZoom = zoom
                }
            }
            document.pdfSession = replacement
        }
    }

    /// Whether the window is split and the side in use has a file and nothing of it to show yet. The other side's buttons stay in the
    /// toolbar meanwhile.
    var isSideInUseLoadingItsFirstFile: Bool {
        guard layout.isSplit, layout.activeTab.path != nil else { return false }
        let documentInUse = activeDocument
        return documentInUse.loadedPath == nil && documentInUse.loadFailure == nil
    }

    /// Opens a side on the right showing the focused tab's note or PDF, as Obsidian's Split right does, or turns a
    /// split one above the other side by side (`TabLayout.split`, `split(_:)`).
    func splitRight() { split(.sideBySide) }

    /// Opens a side below showing the focused tab's note or PDF, or turns a split side by side one above the other.
    func splitDown() { split(.aboveAndBelow) }

    /// Splits the layout in `direction`; a new side shows the focused tab's note or PDF, as Obsidian's Split right
    /// does. A side that existed is only focused, or the split turned, as before. The new side's tab names the file at
    /// once and its pane loads it as it shows (`loadDocumentIfNeeded`), sharing the open document. A drawing, a note too
    /// large to edit or another kind of file leaves the new side empty.
    func split(_ direction: SplitDirection) {
        let wasSplit = layout.isSplit
        let shownDocument = activeDocument
        let shownPath = layout.activeTab.path
        layout.split(direction)
        // The side in front has the keyboard, not the one it was opened from.
        defer { returnKeyboardToActiveNote() }
        guard !wasSplit, layout.isSplit, let shownPath, Self.opensOnBothSides(shownPath), shownDocument.loadedPath == shownPath,
              shownDocument.markdownSession != nil || shownDocument.pdfSession != nil else { return }
        layout.show(shownPath, inTab: layout.activeTab.id, recordsHistory: true)
    }

    /// Opens a second side with the file. Its tab names the file at once, as Split Right's does: with an empty tab there first, that
    /// tab's page showed and the toolbar lost the buttons of the document beside it, all of it undone when the file came.
    /// - Returns: The tab with the file, or nil when it could not be opened: the side then goes away again.
    func openOnNewSide(_ path: VaultPath, pdfPageIndex: Int?) async -> UUID? {
        let tabBeside = layout.activeTab.id
        var newLayout = layout
        let newTabID = newLayout.tabForOpeningInOtherGroup()
        newLayout.show(path, inTab: newTabID, recordsHistory: true)
        layout = newLayout
        // Asked for last: a file asked for before it stays behind.
        _ = documentsOnTheirWay.beginFilling(newTabID, whileInFront: newTabID)
        // The document beside it stays open, so its save holds nothing back.
        saveInBackground(tabBeside)
        if await load(path, into: newTabID, pdfPageIndex: pdfPageIndex, recordsHistory: true) { return newTabID }
        // Unless the tab asks for the file's password, or shows or waits for something else asked for there meanwhile.
        if let document = tabDocuments[newTabID], layout.tab(withID: newTabID)?.path == path, document.loadedPath == nil, !document.isOpening,
           document.loadFailure?.needsPassword != true {
            layout.closeTab(newTabID)
            removeTabDocuments([newTabID])
        }
        return layout.tabID(showing: path)
    }
}
