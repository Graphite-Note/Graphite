/**
 * File: MacFileTreeHighlight.swift
 * --------------------------------
 * Layer: UI
 * Description: Which rows of the Mac file tree are highlighted: while the tree has the keyboard, whose keys rename and
 *              delete what is highlighted, only what the person picked last, and otherwise the folder picked or the open file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension FileTreeController {
    /// Highlights the items picked last where the tree has the keyboard: nothing once their rows are gone, until a row is
    /// picked, another file opens or the keyboard leaves. Without the keyboard, the folder picked last or the open file.
    /// `treeHasKeyboard` is given while the keyboard moves, before the window records it.
    func showHighlight(treeHasKeyboard: Bool? = nil) {
        // Rows chosen together stay chosen while the vault changes around them.
        guard let outlineView, outlineView.numberOfSelectedRows < 2 else { return }
        followLatestMove()
        let hasKeyboard = treeHasKeyboard ?? self.treeHasKeyboard
        var rows = IndexSet(pickedPaths.compactMap(rowShown(for:)))
        if !hasKeyboard {
            let pickedFolder = pickedPaths.count == 1 ? pickedPaths.first.flatMap(shownNode(for:)) : nil
            if pickedFolder?.entry.isDirectory != true || rows.isEmpty {
                rows = IndexSet([(stateWhileFiltering ?? state).selection].compactMap { path in path.flatMap(rowShown(for:)) })
            }
        }
        if let row = rows.first { rowLastHighlighted = row }
        guard rows != outlineView.selectedRowIndexes else { return }
        // A folder the person picked stays selected while the open file's row is hidden.
        if !hasKeyboard, rows.isEmpty, let selectedNode = outlineView.item(atRow: outlineView.selectedRow) as? FileTreeNode,
           selectedNode.entry.isDirectory { return }
        let wasApplyingState = isApplyingState
        isApplyingState = true
        defer { isApplyingState = wasApplyingState }
        if rows.isEmpty { outlineView.deselectAll(nil) } else { outlineView.selectRowIndexes(rows, byExtendingSelection: false) }
    }

    /// Takes the highlight off an item that was deleted, or is moved away, while the tree has the keyboard.
    func itemLeftItsFolder(_ path: VaultPath) {
        guard let outlineView, treeHasKeyboard else { return }
        pickedPaths.removeAll { pickedPath in pickedPath.isInside(path) }
        let rowsThatLeave = outlineView.selectedRowIndexes.filteredIndexSet { row in
            (outlineView.item(atRow: row) as? FileTreeNode)?.path.isInside(path) == true
        }
        let wasApplyingState = isApplyingState
        isApplyingState = true
        defer { isApplyingState = wasApplyingState }
        for row in rowsThatLeave { outlineView.deselectRow(row) }
    }

    /// An item gets another name or folder, from its row, a sheet, a drag or Edit › Undo.
    func itemIsMoved(_ path: VaultPath, to newPath: VaultPath) {
        latestMove = (path, newPath)
        if path.parent != newPath.parent { itemLeftItsFolder(path) }
    }

    /// The up or down arrow while nothing is highlighted: the row next to where the highlight was.
    /// The outline view itself goes to the first row of all, or the last, which opened a file far from it.
    /// - Returns: False when a row is highlighted, or none was highlighted before, which the outline view answers itself.
    func highlightRowBesideLastHighlight(isAbove: Bool) -> Bool {
        guard let outlineView, let rowLastHighlighted, outlineView.numberOfSelectedRows == 0, outlineView.numberOfRows > 0 else { return false }
        let row = min(max(isAbove ? rowLastHighlighted - 1 : rowLastHighlighted, 0), outlineView.numberOfRows - 1)
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
        return true
    }

    /// The keyboard comes to the tree: what it shows highlighted is what the keys act on, or else the open file, once its
    /// row shows.
    func keyboardArrives() {
        let highlightedPaths = chosenNodes().map(\.path)
        pickedPaths = highlightedPaths.isEmpty ? [(stateWhileFiltering ?? state).selection].compactMap { path in path } : highlightedPaths
    }

    /// The keyboard leaves the tree, where no key deletes a row any more: the open file is highlighted if nothing is. A name
    /// typed in a row gives the keyboard back to the tree, so it changes nothing.
    func keyboardLeaves() {
        if case .editing = namingPhase { return }
        if outlineView?.numberOfSelectedRows == 0 { showHighlight(treeHasKeyboard: false) }
    }

    /// Another file opened is what the person picked last. The tab next to one closed, or whose file was deleted, is not, nor
    /// is the open file under its new path.
    func openFileChanged(from previousPath: VaultPath?, to path: VaultPath?) {
        let isAnotherVault = storeOfPickedPaths !== workspace.store
        storeOfPickedPaths = workspace.store
        let previousTab = tabOfOpenFile
        tabOfOpenFile = workspace.activeTabID
        guard path != previousPath || isAnotherVault else { return }
        if !isAnotherVault, let previousPath {
            guard path != nil else { return }
            if let latestMove, previousPath.isInside(latestMove.path), path?.isInside(latestMove.newPath) == true { return }
            if treeHasKeyboard, let previousTab, workspace.layout.tab(withID: previousTab) == nil { return }
        }
        pickedPaths = [path].compactMap { path in path }
        latestMove = nil
    }

    /// Takes the picked items to their new paths once rows show them there.
    private func followLatestMove() {
        guard let latestMove else { return }
        pickedPaths = pickedPaths.map { path in
            guard shownNode(for: path) == nil, path.isInside(latestMove.path),
                  let newPath = try? path.replacingPrefix(latestMove.path, with: latestMove.newPath), // No valid path: not moved.
                  shownNode(for: newPath) != nil else { return path }
            return newPath
        }
    }

    /// The row that shows an item; nil when none does.
    private func rowShown(for path: VaultPath) -> Int? {
        guard let outlineView, let node = shownNode(for: path) else { return nil }
        let row = outlineView.row(forItem: node)
        return row >= 0 ? row : nil
    }
}

#endif
