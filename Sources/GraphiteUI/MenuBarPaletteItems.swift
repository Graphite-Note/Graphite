/**
 * File: MenuBarPaletteItems.swift
 * -------------------------------
 * Layer: UI
 * Description: Menu bar items for commands that were only in the command palette: Focus Mode, the Bookmarks and Calendar
 *              panels, Fold All and Unfold All, Close Other Tabs (with Close Tab and Reopen Closed Tab around it), Pin Tab
 *              and Move Tab to Other Side, the Mac's Find Next, Find Previous and Use Selection for Find in a note, and
 *              the File menu's items after its new items, with Open Vault and the file's saved versions, and View's Reveal in
 *              Sidebar and Collapse All Folders. An item that cannot act is dimmed; a core plugin that is off has none.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What View's panel and fold items do; nil where an item has nothing to act on.
struct ViewMenuPanelActions {
    /// Nil where Focus cannot be seen and ended (a compact width).
    var toggleFocusMode: (() -> Void)?
    var isFocusModeActive = false
    /// Nil while the Bookmarks core plugin is off.
    var showBookmarks: (() -> Void)?
    /// Nil while the Calendar core plugin is off.
    var showCalendar: (() -> Void)?
    /// Nil while no file is in front.
    var revealInSidebar: (() -> Void)?
    /// Nil while every folder of the sidebar is closed.
    var collapseAllFolders: (() -> Void)?
    /// Nil while no note is in front.
    var foldAll: (() -> Void)?
    /// Nil while nothing in the note is folded.
    var unfoldAll: (() -> Void)?
}

/// View's items for Focus Mode, the Bookmarks and Calendar panels, the sidebar's file tree, and the note's folds.
struct ViewMenuPanelItems: View {
    let actions: ViewMenuPanelActions
    /// Whether a core plugin is on, and so has its items here.
    let offers: (CorePlugin) -> Bool
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        if offersFocusMode {
            Button(actions.isFocusModeActive ? "Exit Focus Mode" : "Enter Focus Mode") { actions.toggleFocusMode?() }
                .keyboardShortcut(shortcut(.toggleFocusMode))
                .disabled(actions.toggleFocusMode == nil)
        }
        if offers(.bookmarks) {
            Button("Show Bookmarks") { actions.showBookmarks?() }
                .keyboardShortcut(shortcut(.showBookmarks))
                .disabled(actions.showBookmarks == nil)
        }
        if offers(.calendar) {
            Button("Show Calendar") { actions.showCalendar?() }
                .keyboardShortcut(shortcut(.showCalendar))
                .disabled(actions.showCalendar == nil)
        }
        Button("Reveal in Sidebar") { actions.revealInSidebar?() }
            .keyboardShortcut(shortcut(.revealFile))
            .disabled(actions.revealInSidebar == nil)
        Button("Collapse All Folders") { actions.collapseAllFolders?() }
            .keyboardShortcut(shortcut(.collapseFolders))
            .disabled(actions.collapseAllFolders == nil)
        Divider()
        Button("Fold All") { actions.foldAll?() }
            .keyboardShortcut(shortcut(.foldAll))
            .disabled(actions.foldAll == nil)
        Button("Unfold All") { actions.unfoldAll?() }
            .keyboardShortcut(shortcut(.unfoldAll))
            .disabled(actions.unfoldAll == nil)
    }

    /// The Mac's windows always have Focus Mode; an iPad's window has it only at a width where it can be ended.
    private var offersFocusMode: Bool {
        #if os(macOS)
        true
        #else
        actions.toggleFocusMode != nil
        #endif
    }
}

/// What the tab items do to the tab in front; nil where an item cannot act.
struct TabMenuActions {
    /// Nil, as every other, while a sheet covers the tabs (`WindowCover`).
    var closeTab: (() -> Void)?
    /// Nil while no tab closed in this window can come back.
    var reopenClosedTab: (() -> Void)?
    /// Nil while the tab is the side's only one, and, as the two below, while the library covers it.
    var closeOtherTabs: (() -> Void)?
    var togglePin: (() -> Void)?
    var isPinned = false
    /// Nil on a phone, and while an empty tab is the window's only one.
    var moveToOtherSide: (() -> Void)?
}

/// What the File menu's items for a file's saved versions do; nil where an item has nothing to show.
struct FileVersionsMenuActions {
    /// Nil while no note is in front: only notes have snapshots of their own.
    var showFileRecovery: (() -> Void)?
    var showAllSnapshots: (() -> Void)?
    /// Nil while the file in front has no version waiting for a choice.
    var reviewVersions: (() -> Void)?
}

/// File's File Recovery…, All Snapshots… and Review Versions….
struct FileVersionsMenuItems: View {
    let actions: FileVersionsMenuActions
    let offersFileRecovery: Bool
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        if offersFileRecovery {
            Button("File Recovery…") { actions.showFileRecovery?() }
                .keyboardShortcut(shortcut(.openLocalHistory))
                .disabled(actions.showFileRecovery == nil)
            Button("All Snapshots…") { actions.showAllSnapshots?() }
                .keyboardShortcut(shortcut(.browseSnapshots))
                .disabled(actions.showAllSnapshots == nil)
        }
        Button("Review Versions…") { actions.reviewVersions?() }
            .keyboardShortcut(shortcut(.reviewOtherVersions))
            .disabled(actions.reviewVersions == nil)
    }
}

/// The File menu's items after its new items and New Window: the quick switcher and importing, the file in front, its saved
/// versions, then closing tabs.
struct FileMenuOpeningItems: View {
    let showQuickSwitcher: (@MainActor () -> Void)?
    let importFiles: (@MainActor () -> Void)?
    /// Nil while the Notion importer is off.
    let importFromAnotherApp: (@MainActor () -> Void)?
    let fileActions: FileMenuFileActions?
    let versionsActions: FileVersionsMenuActions
    let tabActions: TabMenuActions
    /// Whether a core plugin is on, and so has its items here.
    let offers: (CorePlugin) -> Bool
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Divider()
        Button("Open Quick Switcher…") { showQuickSwitcher?() }
            .keyboardShortcut(shortcut(.quickSwitcher))
        // PDFs, pictures, Goodnotes and Notability notebooks and folders, copied into the vault (`FileManagementPresentation`).
        Button("Import…") { importFiles?() }
        if offers(.noteAppImport) {
            Button("Import from Another App…") { importFromAnotherApp?() }
                .disabled(importFromAnotherApp == nil)
        }
        Divider()
        FileMenuFileItems(actions: fileActions, offersBookmarks: offers(.bookmarks), shortcut: shortcut)
        Divider()
        FileVersionsMenuItems(actions: versionsActions, offersFileRecovery: offers(.fileRecovery), shortcut: shortcut)
        Divider()
        TabClosingMenuItems(actions: tabActions, shortcut: shortcut)
    }
}

extension FileMenuOpeningItems {
    /// The items, dimmed, while no window with a vault is in front.
    static func withoutAWorkspace(offers: @escaping (CorePlugin) -> Bool,
                                  shortcut: @escaping (GraphiteCommand) -> KeyboardShortcut?) -> FileMenuOpeningItems {
        FileMenuOpeningItems(showQuickSwitcher: nil, importFiles: nil, importFromAnotherApp: nil, fileActions: nil,
                             versionsActions: FileVersionsMenuActions(), tabActions: TabMenuActions(), offers: offers, shortcut: shortcut)
    }
}

extension WorkspaceModel {
    /// File's items after its new items, for this window's workspace.
    func fileMenuOpeningItems(window: WindowActions?, offers: @escaping (CorePlugin) -> Bool,
                              shortcut: @escaping (GraphiteCommand) -> KeyboardShortcut?) -> FileMenuOpeningItems {
        FileMenuOpeningItems(showQuickSwitcher: window?.showQuickSwitcher, importFiles: { self.isChoosingFilesToImport = true },
                             importFromAnotherApp: preferences.isEnabled(.noteAppImport) ? { self.chooseNoteAppExport(into: nil) } : nil,
                             fileActions: fileMenuActions, versionsActions: fileVersionsMenuActions(), tabActions: tabMenuActions(window: window),
                             offers: offers, shortcut: shortcut)
    }

    /// File's items for the saved versions of the file in front, as the command palette offers them.
    func fileVersionsMenuActions() -> FileVersionsMenuActions {
        var actions = FileVersionsMenuActions()
        if preferences.isEnabled(.fileRecovery) {
            actions.showAllSnapshots = { [weak self] in self?.fileRecoveryRequest = FileRecoveryRequest(path: nil) }
        }
        guard let path = fileInFront else { return actions }
        if preferences.isEnabled(.fileRecovery), DocumentKind(path: path) == .markdown {
            actions.showFileRecovery = { [weak self] in self?.fileRecoveryRequest = FileRecoveryRequest(path: path) }
        }
        if conflictVersions.conflictedPaths.contains(path) {
            actions.reviewVersions = { [weak self] in self?.conflictVersions.request = ConflictVersionsRequest(path: path) }
        }
        return actions
    }
}

/// File's Close Tab, Close Other Tabs after it as Safari has it, and Reopen Closed Tab.
struct TabClosingMenuItems: View {
    let actions: TabMenuActions
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button("Close Tab") { actions.closeTab?() }
            .keyboardShortcut(shortcut(.closeTab))
            .disabled(actions.closeTab == nil)
        Button("Close Other Tabs") { actions.closeOtherTabs?() }
            .keyboardShortcut(shortcut(.closeOtherTabs))
            .disabled(actions.closeOtherTabs == nil)
        Button("Reopen Closed Tab") { actions.reopenClosedTab?() }
            .keyboardShortcut(shortcut(.reopenClosedTab))
            .disabled(actions.reopenClosedTab == nil)
    }
}

/// View's Pin Tab and Move Tab to Other Side, beside the other ways of arranging tabs.
struct TabArrangementMenuItems: View {
    let actions: TabMenuActions
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button(actions.isPinned ? "Unpin Tab" : "Pin Tab") { actions.togglePin?() }
            .keyboardShortcut(shortcut(.togglePin))
            .disabled(actions.togglePin == nil)
        Button("Move Tab to Other Side") { actions.moveToOtherSide?() }
            .keyboardShortcut(shortcut(.moveTabToOtherSide))
            .disabled(actions.moveToOtherSide == nil)
    }
}

#if os(macOS)
/// Edit › Find Next, Find Previous and Use Selection for Find for the note in front, as every Mac text editor has them;
/// a PDF in front has its own (`PDFFindMenuItems`).
struct NoteFindMenuItems: View {
    /// Nil while no note is in front.
    let find: ((MarkdownSession.FindRequest) -> Void)?
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button("Find Next") { find?(.next) }
            .keyboardShortcut(shortcut(.findNextInPDF))
            .disabled(find == nil)
        Button("Find Previous") { find?(.previous) }
            .keyboardShortcut(shortcut(.findPreviousInPDF))
            .disabled(find == nil)
        Button("Use Selection for Find") { find?(.useSelection) }
            .keyboardShortcut(shortcut(.useSelectionForFind))
            .disabled(find == nil)
    }
}
#endif

@MainActor
extension WorkspaceModel {
    /// View's panel and fold items for this window, as the command palette offers them.
    func viewMenuPanelActions(window: WindowActions?) -> ViewMenuPanelActions {
        var actions = ViewMenuPanelActions(toggleFocusMode: window?.toggleFocusMode, isFocusModeActive: window?.isFocusModeActive ?? false)
        if preferences.isEnabled(.bookmarks) {
            actions.showBookmarks = { [weak self] in
                self?.showSidebarPanel(.bookmarks)
                window?.showSidebar()
            }
        }
        if preferences.isEnabled(.calendar) {
            actions.showCalendar = { [weak self] in
                self?.showSidebarPanel(.calendar)
                window?.showSidebar()
            }
        }
        if fileInFront != nil { actions.revealInSidebar = { [weak self] in self?.revealCurrentFile() } }
        if !expandedFolders.isEmpty { actions.collapseAllFolders = { [weak self] in self?.collapseAllFolders() } }
        if let note = noteInFront {
            actions.foldAll = { note.foldAll() }
            if !note.foldedKeys.isEmpty { actions.unfoldAll = { note.unfoldAll() } }
        }
        return actions
    }

    /// Find in Note and its other items: a palette, the zoomed picture and the tab overview close first, as the find bar
    /// they lie over takes the keyboard.
    func findInNote(_ request: MarkdownSession.FindRequest, window: WindowActions?) {
        guard let noteInFront else { return }
        window?.uncoverDocuments?()
        noteInFront.requestFind(request, editingMode: defaultEditingMode)
    }

    /// The tab items for the tab in front, as the command palette offers them. None acts on a tab behind a sheet, and
    /// Close Tab closes the zoomed picture or the palette in front of the tabs first. A tab the library covers stays as it
    /// is: the row of tabs marks none then, so nobody could tell which one would go.
    func tabMenuActions(window: WindowActions? = nil) -> TabMenuActions {
        let tab = layout.activeTab
        guard window?.cover?.hasSheet != true else { return TabMenuActions(isPinned: tab.isPinned) }
        let tabCount = layout.focusedGroup.tabs.count
        var actions = TabMenuActions(isPinned: tab.isPinned)
        actions.closeTab = { [weak self] in
            guard let self, window?.cover?.leavesTabsToClose() != false, window?.closeOverlay?() != true, !isFocusedSideUnderLibrary else { return }
            Task { await self.closeTab(tab.id) }
        }
        if layout.canReopenClosedTab {
            actions.reopenClosedTab = { [weak self] in
                guard let self, window?.cover?.leavesTabsInFront() != false else { return }
                Task { await self.reopenClosedTab() }
            }
        }
        guard !isFocusedSideUnderLibrary else { return actions }
        actions.togglePin = { [weak self] in
            guard window?.cover?.leavesTabsInFront() != false else { return }
            self?.togglePin(tab.id)
        }
        if layout.focusedGroup.hasOtherTabsToClose(keeping: tab.id) {
            actions.closeOtherTabs = { [weak self] in
                guard let self, window?.cover?.leavesTabsToClose() != false else { return }
                Task { await self.closeOtherTabs(keeping: tab.id) }
            }
        }
        if tab.path != nil || tab.coreView != nil || tabCount > 1 || layout.isSplit {
            actions.moveToOtherSide = { [weak self] in
                guard window?.cover?.leavesTabsInFront() != false else { return }
                self?.moveTabToOtherGroup(tab.id)
            }
        }
        return actions
    }
}
