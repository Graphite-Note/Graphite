/**
 * File: WorkspaceTabs.swift
 * -------------------------
 * Layer: UI
 * Description: Each tab's documents and opening a file in a tab.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.44
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple

/// What one tab has open: the editor session of its note or PDF, and a heading or search
/// match waiting to be shown there.
/// A PDF a tab showed before another file opened in it, when it was replaced and how far it was zoomed
/// (`TabDocument.replacedPDF`).
struct ReplacedPDF {
    let path: VaultPath
    let session: PDFSession
    let time: ContinuousClock.Instant
    /// Nil when no view showed it.
    let zoom: PDFViewZoom?
}

@MainActor @Observable
final class TabDocument {
    /// The file the sessions belong to; nil until the tab's file is loaded. A tab restored
    /// at launch, or whose file was renamed, loads when it is shown.
    var loadedPath: VaultPath?
    var markdownSession: MarkdownSession?
    var pdfSession: PDFSession?
    /// This tab's view of its PDF: its page and place. The PDF's session can be another tab's too, on the other side
    /// of the split, which keeps a viewer of its own (`PDFSessionViewer`).
    let pdfViewer = PDFSessionViewer()
    var canvasSession: CanvasSession?
    /// A note too large to edit, shown read-only in place of a session.
    var oversizedNote: OversizedNoteDocument?
    /// A heading to show once the note is open (from `[[Note#Heading]]` or the outline).
    var headingScrollRequest: HeadingScrollRequest?
    /// The node the graph's tab centers on, asked for by a note's local graph.
    var graphCenterRequest: GraphCenterRequest?
    /// The graph's filter, as Obsidian's search reads it (`tag:#physics`, `path:"Courses/"`),
    /// kept while other tabs are in front.
    var graphFilterText = ""
    /// The tag chosen in the graph (`#physics`), whose notes stand out while the person opens
    /// them one after another.
    var graphChosenTag: String?
    /// Where the graph was left (its zoom, position and framing), so it comes back as it was
    /// when the tab is in front again.
    var graphPlace: GraphCanvasPlace?
    /// The view a `[[Books.base#Gallery]]` link asked the tab's base to show, until it is shown.
    var baseViewRequest: BaseViewRequest?
    /// The tab's base as the person left it (the view chosen, a column's sort), while another
    /// document is in front and its view is gone.
    let baseModelCache = EmbeddedBaseModelCache(capacity: 1)
    /// The player of the recording or video the tab shows, which a link to a time in it moves (`followTimeLink`).
    @ObservationIgnored let recordingPlayers = ReadingMediaPlayers()
    /// A notebook to create from the tab's note, asked for by the note's menus or the
    /// command palette; the note's pane shows the New Notebook sheet for it.
    var notebookInsertion: NotebookInsertionRequest?
    var isOpening = false
    /// The file the latest open request reads: another than the tab's own (`WorkspaceTab.path`) until it is shown.
    /// It follows a move of the file meanwhile.
    @ObservationIgnored var requestedPath: VaultPath?
    /// The community plugin view an empty tab shows (its leaf's identifier), until a file opens in it.
    var pluginViewIdentifier: String?
    /// What opens the tab's plugin view again after a restart: kept while the view is shown,
    /// and restored from the saved layout until the view's plugin loads.
    @ObservationIgnored var restorablePluginView: SavedTabLayout.PluginView?
    /// The plugins' web view while its page opens the tab's view again, so the view is not opened a second time meanwhile. A page
    /// that ended opens nothing any more.
    @ObservationIgnored weak var pageRestoringPluginView: AnyObject?
    /// Why the tab's file could not be opened, shown in the tab until it is tried again.
    var loadFailure: LoadFailure?
    /// Whether the tab was chosen before its note was loaded, which takes the Mac's keyboard then (`returnKeyboardToActiveNote`).
    @ObservationIgnored var wantsKeyboardOnceLoaded = false
    /// The field being typed in as that was asked for: another one keeps the keyboard.
    @ObservationIgnored weak var fieldTypedInAsKeyboardWasWanted: AnyObject?
    /// Identifies the latest open request, so a slower earlier one cannot replace it.
    @ObservationIgnored var requestIdentifier = UUID()
    /// The latest Back or Forward whose file is still loading; nil once it opened, failed or another file was opened.
    @ObservationIgnored var historyMoveUnderWay: HistoryMoveUnderWay?
    /// A PDF let go of while its tab was hidden, and the page it reopens at.
    @ObservationIgnored var releasedPDFPage: (path: VaultPath, pageIndex: Int)?
    /// The PDF this tab showed before another file opened in it, kept open (with its view, `HiddenPDFViews`) as a
    /// hidden tab's is, so opening it here again reads, lays out and decodes nothing (HUNT-308).
    @ObservationIgnored var replacedPDF: ReplacedPDF?
    /// When the tab was last seen on screen, to keep the most recently hidden PDF open.
    @ObservationIgnored var lastVisibleTime = ContinuousClock.now

    /// Where this tab shows its PDF, to open it there again; nil without a PDF.
    var pdfPlaceToRemember: PDFPagePlace? {
        guard let pdfSession else { return nil }
        return pdfViewer.shownSession === pdfSession ? pdfViewer.placeToRemember() : pdfSession.placeToRemember()
    }

    /// The page this tab shows of its PDF; nil without a PDF.
    var pdfPageIndex: Int? {
        guard let pdfSession else { return nil }
        return pdfViewer.shownSession === pdfSession ? pdfViewer.pageIndex : pdfSession.currentPageIndex
    }

    var hasUnsavedChanges: Bool {
        markdownSession?.hasUnsavedChanges == true || pdfSession?.hasUnsavedChanges == true || canvasSession?.hasUnsavedChanges == true
            || canvasSession?.typedName != nil
    }

    /// Forgets the sessions after their file moved; the tab loads the file again.
    func unload() {
        markdownSession?.discardDraftOfUndoneText()
        loadedPath = nil; markdownSession = nil; pdfSession = nil; canvasSession = nil; oversizedNote = nil
        replacedPDF = nil
    }

    func save() async throws {
        markdownSession?.blockViews.commitOpenFields()
        try await markdownSession?.save()
        try await pdfSession?.save()
        try await canvasSession?.save()
    }

    /// Saves until nothing is left unsaved. The editor stays editable while a save runs, so
    /// a single save can miss text typed during it; callers let the sessions go right after. A picture just pasted may still be
    /// written: its embed goes into the note once it is, and had no note to go to when the tab showed another by then.
    func saveAllChanges() async throws {
        repeat {
            await markdownSession?.lastAttachmentSave?.value
            // Only here, where the canvas goes: any other save leaves a name being typed to Return or Escape.
            canvasSession?.endNaming()
            try await save()
        } while hasUnsavedChanges
    }
}

/// Steps taken in a tab's history whose file is not shown yet: those of every press since the file that is shown,
/// so they are taken back together when the last file cannot be opened.
struct HistoryMoveUnderWay {
    let identifier = UUID()
    let steps: Int
}

/// A view of a `.base` file to show, named by a link's `#View` part.
struct BaseViewRequest: Equatable {
    let path: VaultPath
    let viewName: String
}

/// A file a tab could not open, and why.
struct LoadFailure: Equatable {
    let path: VaultPath
    let message: String
    /// A PDF that opens only with its password, which the tab asks for.
    var needsPassword = false
    /// The page a link asked for, shown once the PDF is unlocked.
    var requestedPageIndex: Int?
}

/// Where a file opens.
/// Which tabs a window shows when it opens its vault.
enum WindowTabsToRestore: Equatable {
    /// The vault's tabs as last left on this device, in any window.
    case vaultsLast
    /// The tabs this window had (`WindowTabs`), kept with the window by the system.
    case window(SavedTabLayout)
    /// One empty tab, for a window opened from another.
    case none
}

/// A window's tabs, which its scene keeps (`@SceneStorage`) so that after a relaunch each
/// window shows its own tabs rather than the ones its vault was last left with elsewhere.
struct WindowTabs: Codable {
    static let sceneStorageKey = "GraphiteWindowTabs"

    let vaultIdentifier: UUID
    let layout: SavedTabLayout

    /// The tabs kept for `vaultIdentifier`; nil when none were, or for another vault.
    static func layout(in data: Data?, forVault vaultIdentifier: UUID) -> SavedTabLayout? {
        // Tabs kept by another build, or for another vault, give way to the vault's last tabs.
        guard let data, let windowTabs = try? JSONDecoder().decode(WindowTabs.self, from: data) else { return nil } // see above
        return windowTabs.vaultIdentifier == vaultIdentifier ? windowTabs.layout : nil
    }
}

enum TabPlacement: Equatable {
    /// The active tab, or a new tab beside it when the active tab is pinned.
    case currentTab
    case newTab
    /// The other side of the split, created when needed ("Open to the right").
    case otherGroup
    /// Beside a tab that keeps what it shows, as a note opened from the graph: the other
    /// side of the split, or the tab next to it (`TabLayout.tabForOpening(besideTab:)`).
    case besideTab(UUID)
    /// A window of its own on the same vault, where the app runs several windows (the iPad
    /// and the Mac); a new tab elsewhere (`GraphiteWindowScene`).
    case newWindow

    /// Where a clicked link opens, as in Obsidian: ⌘ a new tab, ⌥⌘ beside the note, ⇧⌥⌘ a
    /// new window; with neither, the current tab.
    static func forLink(command: Bool, option: Bool, shift: Bool) -> TabPlacement {
        guard command else { return .currentTab }
        if option { return shift ? .newWindow : .otherGroup }
        return .newTab
    }
}

/// Tabs and the split, as in Obsidian: each tab has its own file, history, and pin; the
/// layout is remembered per vault.
extension WorkspaceModel {
    static func tabLayoutKey(for vaultIdentifier: UUID) -> String {
        "GraphiteTabLayout." + vaultIdentifier.uuidString
    }

    var activeDocument: TabDocument { document(for: activeTabID ?? layout.activeTab.id) }

    /// What opening a file on the other side is called: that side is on the left while the right side is focused, and above
    /// or below in a split one above the other. A second side opened again goes where the last one was.
    var openOnOtherSideTitle: String { otherSideTitle(from: layout.focusedGroupID) }

    /// `openOnOtherSideTitle` for what is opened from a tab, whose side is not the one in front when it is right-clicked there.
    func otherSideTitle(fromTab tabID: UUID) -> String { otherSideTitle(from: layout.group(containing: tabID)?.id ?? layout.focusedGroupID) }

    private func otherSideTitle(from groupID: UUID) -> String {
        let opensInFirstSide = layout.isSplit && layout.groups.last?.id == groupID
        return switch layout.splitDirection {
        case .sideBySide: opensInFirstSide ? "Open to the Left" : "Open to the Right"
        case .aboveAndBelow: opensInFirstSide ? "Open Above" : "Open Below"
        }
    }

    /// Whether files offer to open on the other side of a split: not in a phone's compact window, which never shows one
    /// (the file would go to a hidden second side). iPhone Duo open is wide enough for both sides.
    var offersOtherSide: Bool { SettingsDevice.current != .phone || isWindowWideEnoughForSplit }

    /// Beside what is open: on the other side of the split, and in a tab of its own where a phone shows one side.
    var placementBeside: TabPlacement { offersOtherSide ? .otherGroup : .newTab }

    /// `openOnOtherSideTitle` where files offer the other side, nil elsewhere.
    var otherSideTitleIfOffered: String? { offersOtherSide ? openOnOtherSideTitle : nil }

    /// Whether the tab in front shows a note, or reads the one it is about to show.
    var isNoteInFront: Bool {
        guard markdownSession == nil else { return true }
        // A tab made for a file is empty until the file is read; the inspector went and came back meanwhile.
        guard let path = selection ?? fileBeingOpened, DocumentKind(path: path) == .markdown else { return false }
        return activeDocument.loadedPath != path && activeDocument.loadFailure?.path != path
    }

    /// Opens a file that a tab shows a link, a card or a row of. The tab comes in front first: a right-click on the side not in
    /// front leaves the other one there, and the file took the place of the note in it.
    func open(_ path: VaultPath, fromTab tabID: UUID, placement: TabPlacement = .currentTab) {
        activateTab(tabID)
        Task { await open(path, placement: placement) }
    }

    /// Opens the pictures of a tab's note in tabs of their own beside it, as a link to the picture's file opens.
    func pictureTabOpening(fromTab tabID: UUID) -> PictureTabOpening {
        PictureTabOpening(open: { [weak self] path, placement in
            self?.open(path, fromTab: tabID, placement: placement)
        }, otherSideTitle: offersOtherSide ? otherSideTitle(fromTab: tabID) : nil)
    }

    func document(for tabID: UUID) -> TabDocument {
        if let document = tabDocuments[tabID] { return document }
        let document = TabDocument()
        // A view can still ask for a tab that has just closed; its document is not kept.
        if layout.tab(withID: tabID) != nil { tabDocuments[tabID] = document }
        return document
    }

    /// A tab's name wherever tabs are listed (the tab bar, the phone's tab switcher): its
    /// file's name, the title of the plugin view it shows, or "New Tab".
    func title(ofTab tab: WorkspaceTab) -> String {
        if let path = tab.path { return preferences.displayName(for: path) }
        if let identifier = document(for: tab.id).pluginViewIdentifier, let view = communityPlugins.pluginView(withIdentifier: identifier) { return view.title }
        if tab.coreView == .graph { return "Graph View" }
        return "New Tab"
    }

    /// The open note with this path, in whichever tab it is.
    func openMarkdownSession(at path: VaultPath) -> MarkdownSession? {
        tabDocuments.values.lazy.compactMap(\.markdownSession).first { session in session.path == path }
    }

    /// The open note a change made outside its editor goes into: this window's, else another window's with text not saved
    /// yet, which would find its file changed by a write under it and ask about two versions (HUNT-930). Nil when the
    /// file holds the whole text, or the note already waits for an answer about its versions.
    func openNoteTakingChanges(at path: VaultPath) -> MarkdownSession? {
        if let session = openMarkdownSession(at: path) { return session }
        return openNotesOfEveryWindow(at: path).first { session in session.hasUnsavedChanges && !session.hasExternalConflict }
    }

    /// The open sessions of the note, in this window and the others: one text, saved by any of them.
    func openNotesOfEveryWindow(at path: VaultPath) -> [MarkdownSession] {
        guard let store, let location = try? path.url(in: store.root) else { return [] } // Outside the vault: not open.
        return processServices.openNotes.sessions(ofFile: OpenNoteFiles.key(for: location))
    }

    /// Saves a change just made in an open note, which this window's editor does by itself like typing: a tab out of
    /// sight has no editor, and another window's may be hidden.
    func saveChange(in session: MarkdownSession) async throws {
        guard !session.isEditorAttached || openMarkdownSession(at: session.path) !== session else { return }
        try await session.save()
    }

    /// Saves what was read for a while and then put into a note: another note can have opened in its tab meanwhile, and
    /// nothing else saves the one it was read for.
    func saveInsertion(in session: MarkdownSession) async {
        do { try await saveChange(in: session) } catch { errorMessage.report(error) }
    }

    // MARK: Switching

    /// Shows a tab and focuses its side. The tab it replaces on screen is saved, since its
    /// editor, and the editor's pending autosave, go away.
    func activateTab(_ tabID: UUID) {
        // Every text view that takes focus asks for this; writing `layout` for the tab that
        // already has focus would redraw every view that reads it.
        guard layout.activeTab.id != tabID else { return }
        let previousTabID = layout.group(containing: tabID)?.activeTabID
        layout.focus(tabID: tabID)
        // The kind of file only: names stay private, even in the developer's records.
        DiagnosticContext.note("Showed a tab of " + (layout.tab(withID: tabID)?.path.map { path in "a .\(path.fileExtension) file" } ?? "no file"))
        if let previousTabID, previousTabID != tabID {
            forgetKeyboardRequest(ofTab: previousTabID)
            saveInBackground(previousTabID)
        }
    }

    /// Shows a tab in its group without moving focus, as when a link shows a file
    /// already open on the other side.
    func revealTab(_ tabID: UUID) {
        let previousTabID = layout.group(containing: tabID)?.activeTabID
        layout.activateWithoutFocus(tabID: tabID)
        if let previousTabID, previousTabID != tabID { saveInBackground(previousTabID) }
    }

    func focusGroup(_ groupID: UUID) {
        guard layout.focusedGroupID != groupID else { return }
        layout.focus(groupID: groupID)
    }

    func openNewTab(inGroup groupID: UUID? = nil) {
        savingCoveredTabs { layout.addTab(inGroup: groupID) }
    }

    /// Shows the whole vault's graph in a tab of its own, as Obsidian does: the tab that
    /// shows it, else the active tab when it is empty, else a new tab beside it. Given a
    /// file, the graph centers on it; given a filter, it shows only what the filter keeps.
    func showGraph(centeredOn path: VaultPath? = nil, filteredBy filterText: String? = nil) {
        openDocumentChoiceCount += 1
        let activeTab = layout.activeTab
        let isActiveTabEmpty = activeTab.path == nil && activeTab.coreView == nil && tabDocuments[activeTab.id]?.pluginViewIdentifier == nil
        let graphTabID = savingCoveredTabs { layout.showCoreView(.graph, inEmptyTab: isActiveTabEmpty ? activeTab.id : nil) }
        let graphDocument = document(for: graphTabID)
        if let filterText { graphDocument.graphFilterText = filterText }
        if let path { graphDocument.graphCenterRequest = GraphCenterRequest(identifier: path.rawValue) }
    }

    /// Stacks the group's tabs side by side, or unstacks them (Obsidian's "Stack tabs"); the
    /// focused group when none is named.
    func toggleStackedTabs(inGroup groupID: UUID? = nil) {
        let groupID = groupID ?? layout.focusedGroupID
        guard let group = layout.groups.first(where: { group in group.id == groupID }) else { return }
        layout.setStacked(!group.isStacked, inGroup: groupID)
        // The tabs are drawn anew, and the note's editor leaves the window for a moment.
        if groupID == layout.focusedGroupID { returnKeyboardToActiveNote() }
    }

    func togglePin(_ tabID: UUID) {
        guard let tab = layout.tab(withID: tabID) else { return }
        layout.setPinned(!tab.isPinned, tabID: tabID)
    }

    func moveTabToOtherGroup(_ tabID: UUID) {
        savingCoveredTabs { layout.moveTabToOtherGroup(tabID) }
        closeOtherTabsOfItsSide(showingTheFileOf: tabID)
        if layout.activeTab.id == tabID { returnKeyboardToActiveNote() }
    }

    func moveTab(_ tabID: UUID, toGroup groupID: UUID, at position: Int) {
        savingCoveredTabs { layout.moveTab(tabID, toGroup: groupID, at: position) }
        closeOtherTabsOfItsSide(showingTheFileOf: tabID)
        if layout.activeTab.id == tabID { returnKeyboardToActiveNote() }
    }

    /// Moves a tab to the place of another, as a card dropped on another in the tab overview. The tab in use, and the tab
    /// each side shows, stay so.
    func moveTab(_ tabID: UUID, toPlaceOf targetTabID: UUID) {
        let focusedTabID = layout.activeTab.id
        layout.moveTab(tabID, toPlaceOf: targetTabID)
        let shownTabIDs = layout.groups.map(\.activeTabID)
        closeOtherTabsOfItsSide(showingTheFileOf: tabID)
        for shownTabID in shownTabIDs { layout.activateWithoutFocus(tabID: shownTabID) }
        layout.focus(tabID: focusedTabID)
    }

    // MARK: Closing

    /// Closes a tab after saving its file. A tab whose file cannot be saved stays open.
    func closeTab(_ tabID: UUID) async {
        guard await saveBeforeClosing([tabID]) else { return }
        let wasInFront = layout.activeTab.id == tabID
        layout.closeTab(tabID)
        removeTabDocuments([tabID])
        if wasInFront { returnKeyboardToActiveNote() }
    }

    func closeOtherTabs(keeping tabID: UUID) async {
        guard let group = layout.group(containing: tabID) else { return }
        let closingTabs = group.tabs.filter { tab in tab.id != tabID && !tab.isPinned }.map(\.id)
        guard await saveBeforeClosing(closingTabs) else { return }
        let wasInFront = layout.activeTab.id == tabID
        // Only the tabs saved: one opened in the group while they were saved stays open.
        removeTabDocuments(layout.closeOtherTabs(keeping: tabID, onlyClosing: Set(closingTabs)))
        if !wasInFront { returnKeyboardToActiveNote() }
    }

    /// Closes one side of the split with its tabs. A tab opened on that side while the
    /// others were saved is saved too before the side closes.
    func closeGroup(_ groupID: UUID) async {
        var savedTabs: Set<UUID> = []
        while let group = layout.groups.first(where: { group in group.id == groupID }) {
            let unsavedTabs = group.tabs.map(\.id).filter { tabID in !savedTabs.contains(tabID) }
            if unsavedTabs.isEmpty {
                let wasInFront = layout.focusedGroupID == groupID
                removeTabDocuments(layout.closeGroup(groupID))
                if wasInFront { returnKeyboardToActiveNote() }
                return
            }
            guard await saveBeforeClosing(unsavedTabs) else { return }
            savedTabs.formUnion(unsavedTabs)
        }
    }

    /// Forgets the documents of closed tabs. Each is unloaded first: a note editor kept
    /// with its undo history (see `MarkdownEditorRetention`) can still reference the tab's
    /// document, which then no longer shows that note, so the editor is let go of too.
    func removeTabDocuments(_ tabIDs: [UUID]) {
        // A closed tab's file opens where it was left when it is opened again.
        rememberPlaces(of: tabIDs.compactMap { tabID in tabDocuments[tabID] })
        for tabID in tabIDs {
            // A plugin view closes with its tab, as in Obsidian.
            if let pluginViewIdentifier = tabDocuments[tabID]?.pluginViewIdentifier { communityPlugins.closeView(pluginViewIdentifier) }
            tabDocuments[tabID]?.unload()
            tabDocuments[tabID] = nil
        }
        markdownEditorRetention.discardStaleEditors()
        keepOnlyTheViewsOfOpenPDFs()
    }

    /// Whether the vault has a file or folder at `path` now, as another app may have removed it.
    func fileExistsInVault(_ path: VaultPath) -> Bool {
        guard let root = folderAccess?.root, let location = try? path.url(in: root) else { return false } // A path outside the vault names nothing.
        return FileManager.default.fileExists(atPath: location.path)
    }

    /// Opens the file of the tab closed last again, skipping those open again and those
    /// deleted in another app.
    func reopenClosedTab() async {
        guard let path = layout.popClosedPath(fileExists: fileExistsInVault) else { return }
        await returnKeyboardToActiveNote { await open(path, placement: .newTab) }
    }

    func saveBeforeClosing(_ tabIDs: [UUID]) async -> Bool {
        // A tab on screen stays editable while the others save, so all are checked again.
        repeat {
            for tabID in tabIDs {
                guard let document = tabDocuments[tabID] else { continue }
                do { try await document.saveAllChanges() } catch {
                    let name = layout.tab(withID: tabID)?.path?.name ?? "The file"
                    errorMessage = "“\(name)” could not be saved, so its tab stays open. " + error.localizedDescription
                    return false
                }
            }
        } while tabIDs.contains { tabID in tabDocuments[tabID]?.hasUnsavedChanges == true }
        return true
    }

    /// Changes the layout, and saves each tab that was in view on one side and is not any more: its editor, and the
    /// editor's pending autosave, go away, on the side not in front too.
    @discardableResult
    func savingCoveredTabs<Result>(_ change: () -> Result) -> Result {
        let tabsInView = layout.groups.map(\.activeTabID)
        defer { for tabID in tabsInView where !layout.groups.map(\.activeTabID).contains(tabID) { saveInBackground(tabID) } }
        return change()
    }

    func saveInBackground(_ tabID: UUID) {
        guard let document = tabDocuments[tabID] else { return }
        Task {
            do {
                try await document.save()
                releaseHiddenPDFSessions()
            } catch { errorMessage.report(error) }
        }
    }

    // MARK: History

    func goBack() async { await moveInHistory(steps: -1) }
    func goForward() async { await moveInHistory(steps: 1) }

    /// Moves through the active tab's history, `steps` entries at once (back when negative), as the phone's back
    /// button menu does. A file already open in another tab of the same side is shown there rather than opened twice;
    /// a note or PDF the other side shows opens here too, a view of its own (`opensOnBothSides`).
    func moveInHistory(steps: Int) async {
        let tabID = layout.activeTab.id
        guard let target = layout.historyTarget(ofTab: tabID, steps: steps) else { return }
        if let otherTabID = tabAlreadyShowing(target, besides: tabID), otherTabID != tabID {
            activateTab(otherTabID)
            returnKeyboardToActiveNote()
            return
        }
        let document = document(for: tabID)
        let move = HistoryMoveUnderWay(steps: (document.historyMoveUnderWay?.steps ?? 0) + steps)
        document.historyMoveUnderWay = move
        _ = layout.moveInHistory(ofTab: tabID, steps: steps)
        let fieldTypedIn = fieldTypedIn
        let didOpen = await load(target, into: tabID, pdfPageIndex: nil, recordsHistory: false)
        // Back pressed again before this file loaded, or another file opened here: these steps are no longer this press's.
        guard document.historyMoveUnderWay?.identifier == move.identifier else { return }
        document.historyMoveUnderWay = nil
        if didOpen, layout.activeTab.id == tabID { returnKeyboardToActiveNote(unlessTypingLeft: fieldTypedIn) }
        if !didOpen, layout.tab(withID: tabID)?.path != target {
            // The tab stays where it was. Only an entry whose file is gone is dropped: a load
            // can also fail for a while, as on a save conflict or a read error.
            _ = layout.moveInHistory(ofTab: tabID, steps: -move.steps)
            if let root = folderAccess?.root, let location = try? target.url(in: root), !FileManager.default.fileExists(atPath: location.path) {
                layout.removeFromHistory(inside: target, ofTab: tabID)
            }
        }
    }

    // MARK: Loading

    /// Loads the tab's file when it is shown for the first time, or again after it moved.
    func loadDocumentIfNeeded(for tabID: UUID) async {
        guard let path = layout.tab(withID: tabID)?.path else { return }
        let document = document(for: tabID)
        guard document.loadedPath != path, !document.isOpening, document.loadFailure?.path != path else { return }
        // A failure shows in the tab itself; an alert for every restored tab would pile up.
        await load(path, into: tabID, pdfPageIndex: nil, recordsHistory: false, reportsFailure: false)
    }

    /// Opens a password-protected PDF in its tab. The password is kept in memory for this
    /// session only, so the PDF reopens without asking until Graphite quits.
    func unlockPDF(inTab tabID: UUID, password: String) async {
        guard let path = layout.tab(withID: tabID)?.path else { return }
        pdfPasswords[path] = password
        let requestedPageIndex = document(for: tabID).loadFailure?.requestedPageIndex
        let didOpen = await load(path, into: tabID, pdfPageIndex: requestedPageIndex, recordsHistory: false, reportsFailure: false)
        if !didOpen, document(for: tabID).loadFailure?.needsPassword == true { pdfPasswords[path] = nil }
    }

    /// Opens a tab's file again after it could not be opened.
    func retryLoading(tabID: UUID) async {
        document(for: tabID).loadFailure = nil
        await loadDocumentIfNeeded(for: tabID)
    }

    /// Opens `path` in a tab, replacing what it showed, and returns whether it did.
    /// - Parameter reportsFailure: False to show a failure only in the tab, not in an alert.
    /// - Parameter editsOversizedNote: True for Edit Anyway: a note over the limit for editing loads into the editor.
    /// - Parameter filling: For a tab filled behind the one in front, which it replaces there with the file, unless
    ///   another tab was chosen meanwhile: what `DocumentsOnTheirWay.beginFilling` named the load.
    @discardableResult
    func load(_ path: VaultPath, into tabID: UUID, pdfPageIndex: Int?, recordsHistory: Bool, reportsFailure: Bool = true,
              editsOversizedNote: Bool = false, filling: UUID? = nil) async -> Bool {
        defer { documentsOnTheirWay.fileArrived(inTab: tabID) }
        guard let store, let folderAccess else { return false }
        let document = document(for: tabID)
        // A page asked for, as by a link, is shown at its top; otherwise the PDF opens where
        // it was left.
        let isPDFPageRequested = pdfPageIndex != nil
        let pdfPageIndex = pdfPageIndex ?? document.releasedPDFPage.flatMap { releasedPage in releasedPage.path == path ? releasedPage.pageIndex : nil }
        let requestIdentifier = UUID()
        document.requestIdentifier = requestIdentifier
        document.requestedPath = path
        if recordsHistory, let replacedMove = document.historyMoveUnderWay {
            // The file is visited from the one shown, not from the one Back was on its way to.
            document.historyMoveUnderWay = nil
            _ = layout.moveInHistory(ofTab: tabID, steps: -replacedMove.steps)
        }
        document.isOpening = true
        defer { if document.requestIdentifier == requestIdentifier { document.isOpening = false } }
        do {
            try await document.save()
            let newMarkdown: MarkdownSession?
            var newPDF: PDFSession?
            var pdfShownAgain: ReplacedPDF?
            var newCanvas: CanvasSession?
            var newOversizedNote: OversizedNoteDocument?
            switch DocumentKind(path: path) {
            case .markdown:
                let maximumBytes = editsOversizedNote ? MarkdownSession.maximumBytesEditableAnyway : MarkdownSession.maximumEditableBytes
                guard let snapshot = try await snapshotUnlessTooLarge(path, maximumBytes: maximumBytes, in: store) else {
                    newOversizedNote = try await OversizedNoteDocument.open(path, in: store)
                    newMarkdown = nil; newPDF = nil
                    break
                }
                newMarkdown = try await openNoteSession(at: path, snapshot: snapshot, store: store, maximumBytesRead: maximumBytes)
                newPDF = nil
            case .pdf:
                let location = try path.url(in: folderAccess.root)
                // A Graphite drawing saved as PDF opens as a drawing, not as a notebook to annotate.
                if await ImageFileService().isEditableDrawingPDF(at: location) {
                    newPDF = nil
                } else if let sharedSession = pdfSessionOfAnotherTab(showing: path, besides: document, atPage: pdfPageIndex) {
                    // The PDF shows on the other side too: one session, one history, one save, and a view of this
                    // tab's own, at the page a link asked for or beside the other side's place (`PDFSessionViewer`).
                    newPDF = sharedSession
                } else if let shownAgain = await replacedPDFToShowAgain(at: path, in: document) {
                    newPDF = shownAgain.session
                    pdfShownAgain = shownAgain
                } else {
                    newPDF = try await openPDFSession(at: location, password: pdfPasswords[path])
                    if let pdfPageIndex, let newPDF { newPDF.currentPageIndex = min(max(pdfPageIndex, 0), max(newPDF.pageCount - 1, 0)) }
                    if !isPDFPageRequested, let newPDF, let place = rememberedPlace(ofPDFAt: path, pageCount: newPDF.pageCount) {
                        newPDF.currentPageIndex = place.pageIndex
                        newPDF.keptPlace = place
                    }
                }
                newMarkdown = nil
            case .canvas where preferences.isEnabled(.canvas):
                newCanvas = try await openCanvasSession(at: path, store: store)
                newPDF = nil; newMarkdown = nil
            default: newPDF = nil; newMarkdown = nil
            }
            // The tab's editor stayed editable while the file loaded, and its session goes away
            // with the swap below, so what was typed in the meantime is saved first.
            try await document.saveAllChanges()
            guard document.requestIdentifier == requestIdentifier, layout.tab(withID: tabID) != nil else { return false }
            if let movedPath = document.requestedPath, movedPath != path { // It moved since it was read.
                return await load(movedPath, into: tabID, pdfPageIndex: pdfPageIndex, recordsHistory: recordsHistory, reportsFailure: reportsFailure,
                                  editsOversizedNote: editsOversizedNote, filling: filling)
            }
            // Another tab of this side may have opened the same file in the meantime; it keeps it. So does a tab of the
            // other side when this file cannot show twice: a drawing, a canvas, a note too large to edit.
            if let otherTabID = tabKeeping(path, insteadOf: tabID, showsTwice: newMarkdown != nil || newPDF != nil) {
                activateTab(otherTabID)
                return false
            }
            if let openedSession = newPDF { newPDF = pdfSessionToShow(insteadOf: openedSession, at: path, in: document) }
            // The file the tab showed until now opens where it was left, when it is opened again.
            if document.loadedPath != nil, document.loadedPath != path { rememberPlaces(of: [document]) }
            document.headingScrollRequest = nil
            if document.baseViewRequest?.path != path { document.baseViewRequest = nil }
            document.loadFailure = nil
            document.releasedPDFPage = nil
            // The PDF shown until now stays open, as a hidden tab's would, to come back at once.
            if let replacedSession = document.pdfSession, replacedSession !== newPDF, let replacedPath = document.loadedPath, replacedPath != path {
                // Last seen as the tab was last laid out, which orders it among the hidden tabs' PDFs.
                let zoom = document.pdfViewer.shownSession === replacedSession ? document.pdfViewer.view.map(PDFViewZoom.init(of:)) : nil
                document.replacedPDF = ReplacedPDF(path: replacedPath, session: replacedSession, time: document.lastVisibleTime, zoom: zoom)
            }
            if let pdfShownAgain, pdfShownAgain.session === newPDF { showAgain(pdfShownAgain, atPage: pdfPageIndex, in: document) }
            document.markdownSession = newMarkdown; document.pdfSession = newPDF; document.canvasSession = newCanvas; document.loadedPath = path
            document.oversizedNote = newOversizedNote
            // The editor of the note this tab showed before goes with its session.
            markdownEditorRetention.discardStaleEditors()
            showLoaded(path, inTab: tabID, recordsHistory: recordsHistory, filling: filling)
            recentFiles.record(path)
            recordFileUse(path)
            if let currentVaultIdentifier { vaultLibrary.setLastOpenedDocument(path, inVault: currentVaultIdentifier) }
            releaseHiddenPDFSessions()
            checkConflictVersions(of: [path])
            if let newOversizedNote { await tellAboutDraft(ofOversizedNote: newOversizedNote) }
            return true
        } catch let passwordRequired as PDFPasswordRequired {
            // The tab asks for the password; an alert would add nothing.
            if document.requestIdentifier == requestIdentifier {
                document.loadFailure = LoadFailure(path: path, message: passwordRequired.localizedDescription, needsPassword: true,
                                                   requestedPageIndex: pdfPageIndex ?? document.loadFailure?.requestedPageIndex)
                if layout.tab(withID: tabID)?.path != path {
                    showLoaded(path, inTab: tabID, recordsHistory: recordsHistory, filling: filling)
                }
            }
            return false
        } catch where error.isCancellation {
            // A load stopped by its task's cancellation failed at nothing: no alert, and no tab saying it could not be opened (HUNT-332).
            return false
        } catch {
            if let movedPath = await newPlace(ofFileMissingAt: path, in: store, askedForBy: requestIdentifier, in: document) {
                return await load(movedPath, into: tabID, pdfPageIndex: pdfPageIndex, recordsHistory: recordsHistory, reportsFailure: reportsFailure,
                                  editsOversizedNote: editsOversizedNote, filling: filling)
            }
            if document.requestIdentifier == requestIdentifier { document.loadFailure = LoadFailure(path: path, message: error.localizedDescription) }
            if reportsFailure { errorMessage.report(error) }
            return false
        }
    }


    /// Puts the file in its tab, and in one change of the layout the tab in front when it was filled behind another. That
    /// one stayed open to typing while the file was read, so it is saved as it is covered.
    private func showLoaded(_ path: VaultPath, inTab tabID: UUID, recordsHistory: Bool, filling: UUID?) {
        var newLayout = layout
        newLayout.show(path, inTab: tabID, recordsHistory: recordsHistory)
        if let filling, documentsOnTheirWay.comesToFront(filling: filling, insteadOf: newLayout.activeTab.id) { newLayout.focus(tabID: tabID) }
        savingCoveredTabs { layout = newLayout }
    }

    // MARK: Saving the layout

    /// This window's tabs, for its scene to keep; nil before a vault is open.
    func windowTabsToKeep() -> Data? {
        guard let layoutVaultIdentifier else { return nil }
        // Plain values that always encode; a window that keeps none restores the vault's last tabs.
        return try? JSONEncoder().encode(WindowTabs(vaultIdentifier: layoutVaultIdentifier, layout: savedLayoutWithPluginViews())) // see above
    }

    func saveTabLayout() {
        guard let layoutVaultIdentifier else { return }
        // The window keeps them too, plugins' views included, which change no part of `layout`.
        tabsToKeepDidChange()
        guard let data = try? JSONEncoder().encode(savedLayoutWithPluginViews()) else { return } // plain values that always encode
        deviceDefaults.set(data, forKey: Self.tabLayoutKey(for: layoutVaultIdentifier))
    }

    /// Restores the vault's tabs as they were left; their files load as they are shown.
    /// Before tabs existed Graphite remembered one document, which becomes the only tab.
    /// - Parameter windowLayout: The tabs this window had, kept with the window by the
    ///   system; nil for the vault's tabs as last left on this device, in any window.
    /// - Parameter isVaultReopened: The vault was open in this window until now, so an empty tab stays empty (`landsOnNote`).
    func restoreTabLayout(_ windowLayout: SavedTabLayout? = nil, isVaultReopened: Bool = false) {
        guard let currentVaultIdentifier, folderAccess != nil else { return }
        if let saved = windowLayout ?? deviceDefaults.data(forKey: Self.tabLayoutKey(for: currentVaultIdentifier))
            .flatMap({ data in try? JSONDecoder().decode(SavedTabLayout.self, from: data) }) { // tabs saved by another build start the vault afresh
            layout = TabLayout(saved: saved, fileExists: fileExistsInVault)
            takePluginViewsToRestore(from: saved)
        } else if let document = vaultLibrary.vault(withIdentifier: currentVaultIdentifier)?.lastOpenedDocument, fileExistsInVault(document) {
            var restoredLayout = TabLayout()
            restoredLayout.show(document, inTab: restoredLayout.activeTab.id, recordsHistory: true)
            layout = restoredLayout
        }
        // Before the tab waits for its file, so the note loads and shows as one left open does, with no empty tab first.
        if !isVaultReopened { landOnNoteIfNothingIsOpen() }
        documentsOnTheirWay.waitForFile(ofRestoredTab: layout.activeTab.path == nil ? nil : layout.activeTab.id)
        layoutVaultIdentifier = currentVaultIdentifier
        saveTabLayout()
    }
}
