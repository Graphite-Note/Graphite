/**
 * File: MacFileTreeKeyboard.swift
 * -------------------------------
 * Layer: UI
 * Description: What the Mac file tree's rows answer apart from the mouse: Finder's keys on the chosen rows (Return
 *              renames, ⌘⌫ deletes, ⌘C copies), the rows the File menu's file commands act on while the tree has the
 *              keyboard, and the right-click menu of a row or of several chosen together.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

extension FileTreeController {
    /// The chosen rows' nodes: every selected row when `row` is one of them (or no row is given), else the row alone, as
    /// Finder's menu acts on the clicked item when it is not among the chosen ones.
    func chosenNodes(around row: Int? = nil) -> [FileTreeNode] {
        guard let outlineView else { return [] }
        let rows = row.map { row in outlineView.selectedRowIndexes.contains(row) ? outlineView.selectedRowIndexes : IndexSet(integer: row) }
            ?? outlineView.selectedRowIndexes
        return rows.compactMap { row in outlineView.item(atRow: row) as? FileTreeNode }
    }

    /// Renames the selected row's item, or deletes every chosen row's, as their menu does. False while a name is typed in a
    /// row; Return on several rows renames none and is taken, so the Mac does not beep.
    func answer(_ key: FileTreeKey) -> Bool {
        if case .editing = namingPhase { return false }
        let nodes = chosenNodes()
        guard !nodes.isEmpty else { return false }
        switch key {
        case .rename: if nodes.count == 1 { workspace.perform(.rename, on: nodes[0].path, fromFileList: true) }
        case .delete: workspace.performOnChosenItems(.delete, paths: nodes.map(\.path), undoIsVisible: true)
        }
        return true
    }

    /// Puts the chosen items on `pasteboard` as a drag carries them: the vault item for a note's link, the file for Finder.
    func copyChosenItems(to pasteboard: NSPasteboard) {
        guard let outlineView else { return }
        // The chosen rows' own nodes: while a filter shows, a row may be in a folder the tree has not listed.
        let nodes = chosenNodes(), outermostPaths = Set(WorkspaceModel.outermost(nodes.map(\.path)))
        let writers = nodes.filter { node in outermostPaths.contains(node.path) }.compactMap { node in
            self.outlineView(outlineView, pasteboardWriterForItem: node)
        }
        guard !writers.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.writeObjects(writers)
        Task { [workspace] in await workspace.saveEditsBeforeLeaving(of: Array(outermostPaths)) } // Pasted in Finder, it is the file itself.
    }

    /// Whether the window's keys go to the tree.
    var treeHasKeyboard: Bool { outlineView.map { view in view.window?.firstResponder === view } ?? false }

    /// Tells the workspace the rows the File menu's file commands act on: the chosen ones while the tree has the keyboard.
    /// `treeHasKeyboard` is given while the keyboard moves, before the window records it.
    func publishKeyboardSelection(treeHasKeyboard: Bool? = nil) {
        let hasKeyboard = treeHasKeyboard ?? self.treeHasKeyboard
        let entries = hasKeyboard ? chosenNodes().map(\.entry) : []
        if workspace.fileTreeKeyboardSelection != entries { workspace.fileTreeKeyboardSelection = entries }
    }

    /// The menu of the file or folder clicked: the SwiftUI menu the iPad's rows show, drawn as an AppKit menu. A row among
    /// several chosen ones shows the menu for all of them.
    func menu(forRow row: Int) -> NSMenu? {
        let nodes = chosenNodes(around: row)
        if nodes.count > 1 {
            let paths = WorkspaceModel.outermost(nodes.map(\.path))
            let menuContent = FileTreeChosenItemsMenu(
                itemCount: paths.count, deletionTitle: VaultEntryAction.macDeletionTitle(method: workspace.vaultSettings.deletionMethod),
                perform: { [weak self, workspace] action in
                    self?.takeKeyboardFromNoteForUndo(of: action)
                    workspace.performOnChosenItems(action, paths: paths, undoIsVisible: true)
                },
                copy: { [weak self] in self?.copyChosenItems(to: .general) },
                revealInFinder: { [workspace] in RevealInFinderButton.reveal(paths, in: workspace.folderAccess?.root) })
            return NSHostingMenu(rootView: menuContent)
        }
        guard let node = nodes.first else { return nil }
        let menuContent = VaultEntryMenu(entry: node.entry, workspace: workspace, requestCreation: requestCreation,
                                         actionWillRun: { [weak self] action in self?.takeKeyboardFromNoteForUndo(of: action) })
        return NSHostingMenu(rootView: menuContent)
    }

    /// The menu of the space below the last row, where Finder's and Obsidian's file lists make a new item in the folder shown.
    func menuOfEmptySpace() -> NSMenu {
        NSHostingMenu(rootView: FolderCreationMenuItems(directory: .root, isPluginEnabled: workspace.preferences.isEnabled, requestCreation: requestCreation,
                                                        newFolder: { [workspace] directory in workspace.requestNewFolder(in: directory) }))
    }

    /// As `WorkspaceModel.takeKeyboardFromNote(forUndoOf:)`, from whatever has the keyboard beside the tree: a PDF and a
    /// drawing have an Undo of their own too.
    private func takeKeyboardFromNoteForUndo(of action: VaultEntryAction) {
        guard action == .delete || action == .moveTo, !treeHasKeyboard else { return }
        // To the window, not to the tree: a ⌘⌫ meant for a line of the note would delete a file there.
        outlineView?.window?.makeFirstResponder(nil)
    }
}

/// The right-click menu of several rows chosen together, as Finder's: what acts on all of them at once.
struct FileTreeChosenItemsMenu: View {
    let itemCount: Int
    let deletionTitle: String
    let perform: (VaultEntryAction) -> Void
    let copy: () -> Void
    let revealInFinder: () -> Void

    var body: some View {
        Button(VaultEntryAction.moveTo.title(otherSideTitle: ""), systemImage: VaultEntryAction.moveTo.systemImage) { perform(.moveTo) }
        Button(VaultEntryAction.makeCopy.title(otherSideTitle: ""), systemImage: VaultEntryAction.makeCopy.systemImage) { perform(.makeCopy) }
        Button("Copy \(itemCount) Items", systemImage: "doc.on.doc", action: copy)
        Button("Reveal in Finder", systemImage: "finder", action: revealInFinder)
        Divider()
        Button(deletionTitle, systemImage: VaultEntryAction.delete.systemImage, role: .destructive) { perform(.delete) }
    }
}
#endif
