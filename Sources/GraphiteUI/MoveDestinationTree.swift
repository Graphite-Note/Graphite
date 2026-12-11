/**
 * File: MoveDestinationTree.swift
 * -------------------------------
 * Layer: UI
 * Description: The folders Move to… offers, as a tree of names the way the file list shows them: which folders sit in
 *              which, which rows show for the folders opened, where the moved items are now, which folders they cannot
 *              go into, and the folders moved into lately that come first under Recent.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

/// The vault's folders arranged for Move to…: asked for on 2026-12-11, "moving files around to other folders in the vault
/// is not easy nor is smooth", when the sheet listed every folder by its whole path.
struct MoveDestinationTree: Equatable {
    /// A row of the tree: a folder at its depth below the vault's top level.
    struct Row: Equatable, Identifiable {
        let folder: VaultPath
        let depth: Int
        let hasFolderInside: Bool
        var id: String { folder.rawValue }
    }

    /// The items being moved.
    let movedPaths: [VaultPath]
    /// The folders inside each folder (the vault's top level under `.root`) that the items may go into, sorted as Finder
    /// sorts names.
    private let foldersByParent: [VaultPath: [VaultPath]]
    /// Every folder the items may go into, the vault's top level not counted.
    let destinations: [VaultPath]

    /// `folders` is every folder of the vault, as `VaultFolderListing` walks them; a folder being moved and the folders
    /// inside it are left out, since a folder cannot go into itself.
    init(folders: [VaultPath], moving movedPaths: [VaultPath]) {
        self.movedPaths = movedPaths
        let allowed = folders.filter { folder in !movedPaths.contains { movedPath in folder.isInside(movedPath) } }
        destinations = allowed
        var grouped: [VaultPath: [VaultPath]] = [:]
        for folder in allowed { grouped[folder.parent, default: []].append(folder) }
        foldersByParent = grouped.mapValues { siblings in
            siblings.sorted { leftFolder, rightFolder in leftFolder.name.localizedStandardCompare(rightFolder.name) == .orderedAscending }
        }
    }

    /// The folders directly inside `folder`.
    func folders(inside folder: VaultPath) -> [VaultPath] { foldersByParent[folder] ?? [] }

    /// The rows shown with the folders of `opened` showing what is inside them: the vault's top-level folders, and below
    /// each opened folder the folders inside it, one level deeper.
    func rows(opened: Set<VaultPath>) -> [Row] {
        var rows: [Row] = []
        func appendRows(inside parent: VaultPath, depth: Int) {
            for folder in folders(inside: parent) {
                let hasFolderInside = !folders(inside: folder).isEmpty
                rows.append(Row(folder: folder, depth: depth, hasFolderInside: hasFolderInside))
                if hasFolderInside, opened.contains(folder) { appendRows(inside: folder, depth: depth + 1) }
            }
        }
        appendRows(inside: .root, depth: 0)
        return rows
    }

    /// The folder every moved item is in now, where moving changes nothing; nil when they are in different folders.
    var currentFolder: VaultPath? {
        guard let first = movedPaths.first?.parent, movedPaths.allSatisfy({ path in path.parent == first }) else { return nil }
        return first
    }

    /// Whether moving into `folder` would change nothing: every item is in it already.
    func isCurrent(_ folder: VaultPath) -> Bool {
        !movedPaths.isEmpty && movedPaths.allSatisfy { path in path.parent == folder }
    }

    /// The folders opened when the sheet appears: those around the items' own folder, and that folder itself, so it is
    /// in sight with the folders next to it and inside it.
    var initiallyOpened: Set<VaultPath> {
        guard let currentFolder, currentFolder != .root else { return [] }
        var opened: Set<VaultPath> = [currentFolder]
        var ancestor = currentFolder.parent
        while ancestor != .root {
            opened.insert(ancestor)
            ancestor = ancestor.parent
        }
        return opened
    }

    /// The folders whose path holds `query`, for the sheet's search.
    func matches(_ query: String, limit: Int) -> [VaultPath] {
        Array(destinations.lazy.filter { folder in folder.rawValue.localizedCaseInsensitiveContains(query) }.prefix(limit))
    }

    /// At most `limit` folders of `ranked` (most used first) that still exist, can be moved into, and are not where the
    /// items are now.
    func recent(from ranked: [VaultPath], limit: Int = 3) -> [VaultPath] {
        let existing = Set(destinations)
        return Array(ranked.lazy.filter { folder in existing.contains(folder) && !isCurrent(folder) }.prefix(limit))
    }
}
