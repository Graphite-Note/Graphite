/**
 * File: WorkspaceMoreMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The workspace's own commands (finding a file, the command palette, Focus, Close Window) as the last
 *              sections of a document's More menu, and the window's More menu for a document without one.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 18/12/2026
 */

import SwiftUI

/// The workspace's own commands, which a regular-width window keeps in the More menu rather
/// than in the toolbar, so the toolbar holds the document's controls and the title has room:
/// finding a file, the command palette, and Focus. A compact width has the first two in its
/// bottom bar; all three are in the menu bar with their keyboard shortcuts.
struct WorkspaceMoreMenuActions {
    let showQuickSwitcher: () -> Void
    let showCommandPalette: () -> Void
    let toggleFocusMode: () -> Void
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
            Menu("More", systemImage: "ellipsis") { WorkspaceMoreMenuItems() }
                .help("More")
                // No ▾ beside the symbol, as the note's, the PDF's and the canvas's More (seen in an empty tab, 2026-12-14).
                .menuIndicator(.hidden)
                .tint(.primary)
        }
        #endif
    }
}
