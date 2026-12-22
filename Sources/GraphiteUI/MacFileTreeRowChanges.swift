/**
 * File: MacFileTreeRowChanges.swift
 * ---------------------------------
 * Layer: UI
 * Description: The rows that come and go when a folder of the Mac's file tree is listed again, in place of a reload of
 *              the whole folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit

/// The rows to take out and put in to get from one listing of a folder to the next, when the rows kept are in the same
/// order in both.
struct FileTreeRowChange: Equatable {
    /// Places in the previous listing.
    let removed: IndexSet
    /// Places in the new listing.
    let inserted: IndexSet
    /// More rows than this are listed again as a whole, which costs less than moving each.
    static let maximumRowCount = 500

    /// Nil when the rows kept changed places, as after another sort order, or when too many come and go.
    init?<RowIdentifier: Hashable>(from previousRows: [RowIdentifier], to newRows: [RowIdentifier]) {
        let previousSet = Set(previousRows), newSet = Set(newRows)
        removed = IndexSet(previousRows.indices.filter { index in !newSet.contains(previousRows[index]) })
        inserted = IndexSet(newRows.indices.filter { index in !previousSet.contains(newRows[index]) })
        guard removed.count + inserted.count <= Self.maximumRowCount else { return nil }
        guard previousRows.lazy.filter({ row in newSet.contains(row) }).elementsEqual(newRows.lazy.filter { row in previousSet.contains(row) })
        else { return nil }
    }
}

extension FileTreeOutlineView {
    /// Shows a folder's new listing, or the root's for a nil `folder`, once the data source holds it: only the rows that
    /// came or went change, so the others keep their views, their selection and what is unfolded below them. A folder that
    /// is folded or out of sight has no rows to change and is only marked as listed again.
    /// - Returns: Whether the rows were reloaded as a whole instead, which folds what the reload no longer knows.
    @discardableResult
    func showRows(of folder: FileTreeNode?, from previousNodes: [FileTreeNode], to newNodes: [FileTreeNode],
                  slidingIn: Bool = false) -> Bool {
        let showsFolder = folder.map { node in row(forItem: node) >= 0 && isItemExpanded(node) } ?? !previousNodes.isEmpty
        guard showsFolder, let change = FileTreeRowChange(from: previousNodes.map(ObjectIdentifier.init), to: newNodes.map(ObjectIdentifier.init)) else {
            if let folder { reloadItem(folder, reloadChildren: true) } else { reloadData() }
            return true
        }
        guard !change.removed.isEmpty || !change.inserted.isEmpty else { return false }
        beginUpdates()
        removeItems(at: change.removed, inParent: folder, withAnimation: [])
        insertItems(at: change.inserted, inParent: folder, withAnimation: slidingIn ? .slideDown : [])
        endUpdates()
        return false
    }

    /// Folds or unfolds a folder clicked on, its rows sliding as they do for its disclosure triangle.
    func toggleExpansion(of folder: FileTreeNode) {
        let isExpanded = isItemExpanded(folder)
        // Under Reduce Motion the rows are there, or gone, at once.
        let target = GraphiteMotion.isReduced ? self : animator()
        if isExpanded { target.collapseItem(folder) } else { target.expandItem(folder) }
    }
}
#endif
