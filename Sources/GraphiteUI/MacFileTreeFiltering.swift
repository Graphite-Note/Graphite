/**
 * File: MacFileTreeFiltering.swift
 * --------------------------------
 * Layer: UI
 * Description: The Mac file tree's rows while the Files panel's filter narrows it: the matches, the folders above them,
 *              and a matching folder's whole content, made from the vault's names as the outline view asks for them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// What the Mac's outline shows while the filter narrows the tree, read from `FileTreeNameFilterResult` alone: no
/// folder is listed from disk. Its nodes are its own, so the tree's nodes, with the contents their folders listed, wait
/// unchanged for the filter to be cleared. A folder's nodes are made the first time the outline view asks for them, and
/// kept from one letter to the next: the outline view knows a folder it has open by its node, and opening 300 folders
/// again at each letter was most of what the letter cost.
@MainActor
final class FilteredFileTree {
    /// The filter as the sidebar shows it: its matches, and the folders it shows expanded.
    struct Filter: Equatable {
        var isFiltering = false
        /// Nil while the vault's names are being read: the tree is then empty.
        var result: FileTreeNameFilterResult?
        var expandedFolders: Set<VaultPath> = []
        var text = ""
    }

    private(set) var result: FileTreeNameFilterResult?
    private(set) var rootNodes: [FileTreeNode] = []
    private(set) var nodesByPath: [VaultPath: FileTreeNode] = [:]
    /// Every node made since the filter was typed, also those the present text leaves out.
    private var madeNodes: [VaultPath: FileTreeNode] = [:]
    /// The rows as the filter last showed them; nil before the first, and once the person opened or closed a folder.
    private var shownRows: [FileTreeRow]?
    private var expandedFolders: Set<VaultPath> = []
    private var hasShownFilter = false

    /// Shows the filter's matches with its expanded folders. A letter that leaves the same rows, as most do after the
    /// first few, only draws again the part of their names it matches.
    func show(_ filter: Filter, in outlineView: NSOutlineView) {
        let previouslyExpanded = expandedFolders
        expandedFolders = filter.expandedFolders
        guard !hasShownFilter || filter.result != result else {
            if expandedFolders != previouslyExpanded { shownRows = nil }
            for path in previouslyExpanded.subtracting(expandedFolders) {
                if let node = nodesByPath[path] { outlineView.collapseItem(node) }
            }
            return expandFolders(in: outlineView)
        }
        hasShownFilter = true
        result = filter.result
        let rows = filter.result?.rows(expandedFolders: expandedFolders) ?? []
        if rows == shownRows { return drawRowsAgain(in: outlineView) }
        shownRows = rows
        // A folder to be closed gets a new node, which the outline view has never opened.
        for path in previouslyExpanded.subtracting(expandedFolders) { madeNodes[path] = nil }
        nodesByPath = [:]
        rootNodes = makeNodes(for: result?.shownChildren(of: .root) ?? [], parent: nil)
        outlineView.reloadData()
        expandFolders(in: outlineView)
    }

    /// Outermost first: a folder's rows are made as it expands, and those inside it expand after.
    private func expandFolders(in outlineView: NSOutlineView) {
        // Together, so the outline view places its rows once and not after each folder.
        outlineView.beginUpdates()
        defer { outlineView.endUpdates() }
        for path in expandedFolders.sorted(by: { leftPath, rightPath in leftPath.rawValue.count < rightPath.rawValue.count }) {
            guard let node = nodesByPath[path], node.parent.map(outlineView.isItemExpanded) ?? true, !outlineView.isItemExpanded(node) else { continue }
            outlineView.expandItem(node)
        }
    }

    /// The rows are the same and their marked parts are not. What a closed folder holds may differ, and is asked for again.
    private func drawRowsAgain(in outlineView: NSOutlineView) {
        for node in nodesByPath.values where node.children != nil && !expandedFolders.contains(node.path) {
            node.children = nil
            outlineView.reloadItem(node, reloadChildren: true)
        }
        var drawnRows = IndexSet()
        outlineView.enumerateAvailableRowViews { _, row in drawnRows.insert(row) }
        outlineView.reloadData(forRowIndexes: drawnRows, columnIndexes: IndexSet(integer: 0))
    }

    /// What a folder shows while filtering, made on first asking.
    func children(of node: FileTreeNode) -> [FileTreeNode] {
        if let children = node.children { return children }
        let children = makeNodes(for: result?.shownChildren(of: node.path) ?? [], parent: node)
        node.children = children
        return children
    }

    private func makeNodes(for entries: [VaultEntry], parent: FileTreeNode?) -> [FileTreeNode] {
        entries.map { entry in
            let node = keptNode(for: entry) ?? FileTreeNode(entry: entry, parent: parent)
            node.entry = entry
            node.parent = parent
            node.children = nil
            madeNodes[entry.path] = node
            nodesByPath[entry.path] = node
            return node
        }
    }

    private func keptNode(for entry: VaultEntry) -> FileTreeNode? {
        madeNodes[entry.path].flatMap { node in node.entry.isDirectory == entry.isDirectory ? node : nil }
    }
}

extension FileTreeController {
    /// The part of a row's title the filter matched, as a range of the title and extension drawn.
    static func filterHighlightRange(of text: String, inTitle title: String, extensionSuffix: String?) -> NSRange? {
        let drawnTitle = title + (extensionSuffix ?? "")
        guard let matchedRange = VaultNameMatching.matchedRange(of: text, in: drawnTitle) else { return nil }
        return NSRange(matchedRange, in: drawnTitle)
    }
}
#endif
