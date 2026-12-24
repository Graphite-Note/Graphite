/**
 * File: WorkspaceMoreMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The workspace's own commands (finding a file, the command palette, Focus, Close Window) as the last
 *              sections of a document's More menu, and the window's More menu for a document without one.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 24/12/2026
 */

import SwiftUI

/// The workspace's own commands, which a regular-width window keeps in the More menu rather
/// than in the toolbar, so the toolbar holds the document's controls and the title has room:
/// finding a file, the command palette, and Focus. A compact width has the first two in its
/// bottom bar; all three are in the menu bar with their keyboard shortcuts. They always act on the same window, so two
/// values with the same commands are equal and views that read them do not update needlessly.
struct WorkspaceMoreMenuActions: Equatable {
    let showQuickSwitcher: () -> Void
    let showCommandPalette: () -> Void
    let toggleFocusMode: () -> Void
    /// The tabs' commands while no row of tabs has them; nil elsewhere.
    var tabs: WorkspaceTabCommands?
    static func == (leftActions: WorkspaceMoreMenuActions, rightActions: WorkspaceMoreMenuActions) -> Bool {
        (leftActions.tabs == nil) == (rightActions.tabs == nil)
    }
}

/// The buttons of a row of tabs, for a window that shows no such row (`TabBarVisibility`).
struct WorkspaceTabCommands {
    let openNewTab: () -> Void
    let splitRight: () -> Void
    let showAllTabs: () -> Void
}

extension EnvironmentValues {
    /// Set by the window in regular widths; nil where the bottom bar has these commands.
    @Entry var workspaceMoreMenuActions: WorkspaceMoreMenuActions? = nil
}

/// The workspace's commands as the last section of a document's More menu, then Close Window while the iPad has another
/// window, in every width: a window beside another is often compact.
struct WorkspaceMoreMenuItems: View {
    @Environment(\.workspaceMoreMenuActions) private var actions
    @Environment(\.windowClosing) private var windowClosing

    var body: some View {
        if let actions {
            if let tabs = actions.tabs {
                Section {
                    Button("New Tab", menuSymbol: "plus") { tabs.openNewTab() }
                    Button("Split Right", menuSymbol: "rectangle.split.2x1") { tabs.splitRight() }
                    Button("Show All Tabs", menuSymbol: "square.on.square") { tabs.showAllTabs() }
                }
            }
            Section {
                Button("Quick Switcher…", menuSymbol: "magnifyingglass") { actions.showQuickSwitcher() }
                Button("Command Palette…", menuSymbol: "command") { actions.showCommandPalette() }
                Button("Focus", menuSymbol: "arrow.up.left.and.arrow.down.right") { actions.toggleFocusMode() }
                    .help("Hide sidebars and tabs")
            }
        }
        if let windowClosing {
            Section {
                Button("Close Window", menuSymbol: "rectangle.badge.xmark", action: windowClosing.closeWindow)
            }
        }
    }
}

/// The window's More menu, for a document without one of its own or an empty tab: on iOS in the system's overflow menu
/// (•••), the one such menu of the bar.
struct WindowMoreMenu: ToolbarContent {
    var body: some ToolbarContent {
        #if os(iOS)
        ToolbarOverflowMenu { WorkspaceMoreMenuItems().tint(.primary) }
        #else
        ToolbarItem(placement: .primaryAction) {
            ToolbarMenuMadeOnClick(title: "More", systemImage: "ellipsis") { WorkspaceMoreMenuItems() }
                .help("More")
                .tint(.primary)
        }
        #endif
    }
}
