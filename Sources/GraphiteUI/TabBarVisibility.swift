/**
 * File: TabBarVisibility.swift
 * ----------------------------
 * Layer: UI
 * Description: Whether a side of the window shows its row of tabs: on the Mac from its second tab, as Safari's.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// A side with one tab on the Mac shows no row of tabs: the toolbar already names its document, so the row would spend 44
/// points above the page on one tab and three buttons whose commands are in the File and View menus (New Tab ⌘T, Show
/// All Tabs, Split Right). The row comes back with a second tab, a split, stacked tabs, Library mode's home button, or
/// where the row holds Write, Undo and Redo (`DocumentToolbarLayout.showsControlsInTabBar`). The iPad and the iPhone keep
/// their rows as they are, but for iPhone Duo open with its bars on the side (`sideBarsEdge`), which has 669 points of
/// height: there ••• has the three commands while the row is away (`WorkspaceTabCommands`).
enum TabBarVisibility {
    static func isShown(on device: SettingsDevice, tabCount: Int, isSplit: Bool, isStacked: Bool, showsLibraryHome: Bool,
                        holdsDocumentControls: Bool, barsStandOnSide: Bool = false) -> Bool {
        guard device == .mac || barsStandOnSide else { return true }
        return tabCount > 1 || isSplit || isStacked || showsLibraryHome || holdsDocumentControls
    }
}
