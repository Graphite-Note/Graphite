/**
 * File: MacFileTreeKeyboard.swift
 * -------------------------------
 * Layer: UI
 * Description: What the Mac file tree's rows answer apart from the mouse: Finder's keys on the selected row (Return
 *              renames, ⌘⌫ deletes), the row the File menu's file commands act on while the tree has the keyboard, and a
 *              row's right-click menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

extension FileTreeController {
    /// Renames or deletes the selected row's item, as its menu does. False while a name is typed in a row.
    func answer(_ key: FileTreeKey, on node: FileTreeNode) -> Bool {
        if case .editing = namingPhase { return false }
        switch key {
        case .rename: workspace.perform(.rename, on: node.path, fromFileList: true)
        case .delete: workspace.perform(.delete, on: node.path, fromFileList: true)
        }
        return true
    }

    /// Tells the workspace the row the File menu's file commands act on: the selected one while the tree has the keyboard.
    /// `treeHasKeyboard` is given while the keyboard moves, before the window records it.
    func publishKeyboardSelection(treeHasKeyboard: Bool? = nil) {
        let hasKeyboard = treeHasKeyboard ?? outlineView.map { view in view.window?.firstResponder === view } ?? false
        let entry = hasKeyboard ? outlineView.flatMap { view in view.item(atRow: view.selectedRow) as? FileTreeNode }?.entry : nil
        if workspace.fileTreeKeyboardSelection != entry { workspace.fileTreeKeyboardSelection = entry }
    }

    /// The menu of the file or folder clicked: the SwiftUI menu the iPad's rows show,
    /// drawn as an AppKit menu.
    func menu(forRow row: Int) -> NSMenu? {
        guard let outlineView, let node = outlineView.item(atRow: row) as? FileTreeNode else { return nil }
        let menuContent = VaultEntryMenu(entry: node.entry, workspace: workspace, requestCreation: requestCreation)
        return NSHostingMenu(rootView: menuContent)
    }
}
#endif
