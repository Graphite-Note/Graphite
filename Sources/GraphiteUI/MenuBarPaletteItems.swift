/**
 * File: MenuBarPaletteItems.swift
 * -------------------------------
 * Layer: UI
 * Description: Menu bar items for commands that were only in the command palette: Focus Mode, the Bookmarks and Calendar
 *              panels, Fold All and Unfold All, Close Other Tabs (with Close Tab and Reopen Closed Tab around it), Pin Tab
 *              and Move Tab to Other Side, and the Mac's Find Next, Find Previous and Use Selection for Find in a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

/// What View's panel and fold items do; nil where an item has nothing to act on.
struct ViewMenuPanelActions {
    /// Nil where Focus cannot be seen and ended (a compact width).
    var toggleFocusMode: (() -> Void)?
    var isFocusModeActive = false
    /// Nil while the Bookmarks core plugin is off.
    var showBookmarks: (() -> Void)?
    /// Nil while the Calendar core plugin is off.
    var showCalendar: (() -> Void)?
    /// Nil while no note is in front.
    var foldAll: (() -> Void)?
    /// Nil while nothing in the note is folded.
    var unfoldAll: (() -> Void)?
}

/// View's items for Focus Mode, the Bookmarks and Calendar panels, and the note's folds.
struct ViewMenuPanelItems: View {
    let actions: ViewMenuPanelActions
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        if let toggleFocusMode = actions.toggleFocusMode {
            Button(actions.isFocusModeActive ? "Exit Focus Mode" : "Enter Focus Mode", action: toggleFocusMode)
                .keyboardShortcut(shortcut(.toggleFocusMode))
        }
        if let showBookmarks = actions.showBookmarks {
            Button("Show Bookmarks", action: showBookmarks)
                .keyboardShortcut(shortcut(.showBookmarks))
        }
        if let showCalendar = actions.showCalendar {
            Button("Show Calendar", action: showCalendar)
                .keyboardShortcut(shortcut(.showCalendar))
        }
        Divider()
        Button("Fold All") { actions.foldAll?() }
            .keyboardShortcut(shortcut(.foldAll))
            .disabled(actions.foldAll == nil)
        Button("Unfold All") { actions.unfoldAll?() }
            .keyboardShortcut(shortcut(.unfoldAll))
            .disabled(actions.unfoldAll == nil)
    }
}

/// What the tab items do to the tab in front; nil where an item cannot act.
struct TabMenuActions {
    var closeTab: (() -> Void)?
    /// Nil while no tab closed in this window can come back.
    var reopenClosedTab: (() -> Void)?
    /// Nil while the tab is the side's only one.
    var closeOtherTabs: (() -> Void)?
    var togglePin: (() -> Void)?
    var isPinned = false
    /// Nil on a phone, and while an empty tab is the window's only one.
    var moveToOtherSide: (() -> Void)?
}

/// File's Close Tab, Close Other Tabs after it as Safari has it, and Reopen Closed Tab.
struct TabClosingMenuItems: View {
    let actions: TabMenuActions
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button("Close Tab") { actions.closeTab?() }
            .keyboardShortcut(shortcut(.closeTab))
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
        if let note = markdownSession {
            actions.foldAll = { note.foldAll() }
            if !note.foldedKeys.isEmpty { actions.unfoldAll = { note.unfoldAll() } }
        }
        return actions
    }

    /// The tab items for the tab in front, as the command palette offers them.
    func tabMenuActions() -> TabMenuActions {
        let tab = layout.activeTab
        let tabCount = layout.focusedGroup.tabs.count
        var actions = TabMenuActions(togglePin: { [weak self] in self?.togglePin(tab.id) }, isPinned: tab.isPinned)
        actions.closeTab = { [weak self] in
            guard let self else { return }
            Task { await self.closeTab(tab.id) }
        }
        if layout.canReopenClosedTab {
            actions.reopenClosedTab = { [weak self] in
                guard let self else { return }
                Task { await self.reopenClosedTab() }
            }
        }
        if tabCount > 1 {
            actions.closeOtherTabs = { [weak self] in
                guard let self else { return }
                Task { await self.closeOtherTabs(keeping: tab.id) }
            }
        }
        if tab.path != nil || tab.coreView != nil || tabCount > 1 || layout.isSplit {
            actions.moveToOtherSide = { [weak self] in self?.moveTabToOtherGroup(tab.id) }
        }
        return actions
    }
}
