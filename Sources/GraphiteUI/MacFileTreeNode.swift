/**
 * File: MacFileTreeNode.swift
 * ---------------------------
 * Layer: UI
 * Description: A file or folder of the Mac's file tree, as the outline view knows it.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import GraphiteCore

/// A file or folder of the tree. A node is kept for as long as its path is listed, so the
/// outline view, which knows rows by their item, keeps a folder's expansion and a file's
/// selection when its folder is listed again.
@MainActor
final class FileTreeNode {
    let path: VaultPath
    var entry: VaultEntry
    /// A folder's contents as last listed; nil until it is listed.
    var children: [FileTreeNode]?
    weak var parent: FileTreeNode?

    init(entry: VaultEntry, parent: FileTreeNode?) {
        path = entry.path
        self.entry = entry
        self.parent = parent
    }
}
#endif
