/**
 * File: WorkspaceFolderReveal.swift
 * ---------------------------------
 * Layer: UI
 * Description: Showing a file or a folder in the sidebar's file tree, as Reveal current file, Reveal in Sidebar, a
 *              folder search result and the file tree's filter ask, and as a vault opens for the file in front, and asking
 *              for the Files panel's filter field.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// A request to show a file in the sidebar's file list, drained by the sidebar. Each request
/// is new, so revealing the same file twice scrolls to it twice.
struct FileRevealRequest: Equatable {
    let path: VaultPath
    /// False as a vault opens, when nobody asked: a sidebar that is hidden stays hidden, and scrolls to the file once it shows.
    var showsHiddenSidebar = true
    let token = UUID()
}

extension WorkspaceModel {
    /// Shows a folder in the sidebar's file tree, wherever this is asked from: the Files panel in place of a search, a
    /// plugin's view or the filter, the folder and every folder above it expanded, the folder marked, and a request that
    /// shows the sidebar and scrolls the tree to it (`fileRevealRequest`, as for "Reveal current file").
    func revealFolder(_ folder: VaultPath) {
        showFileTree()
        fileTreeContents.filter.clear()
        var expandedFolder = folder
        while !expandedFolder.rawValue.isEmpty {
            expandedFolders.insert(expandedFolder)
            expandedFolder = expandedFolder.parent
        }
        fileTreeContents.revealedFolder = folder
        fileRevealRequest = FileRevealRequest(path: folder)
    }

    /// Shows the current file in the sidebar's file list, wherever this is asked from (`revealInSidebar`).
    func revealCurrentFile() {
        guard let path = selection else { return }
        revealInSidebar(path)
    }

    /// Shows a file in the sidebar's file list, as a search result's or a backlink's Reveal in Sidebar asks: the Files
    /// panel in place of a search or a plugin's view, every folder above the file open, and a request that shows the
    /// sidebar and scrolls the list to the file.
    func revealInSidebar(_ path: VaultPath) {
        showFileTree()
        // The file shows in the tree as it is, not among a filter's matches.
        fileTreeContents.filter.clear()
        fileTreeContents.revealedFolder = nil
        openFolders(above: path)
        fileRevealRequest = FileRevealRequest(path: path)
    }

    /// Opens the folders above the file in front as its vault opens, so the sidebar shows which file is open. The panel
    /// shown and a hidden sidebar stay as they were left. A phone shows the file or the list, never one beside the other,
    /// and keeps its folders as they were.
    func showFrontFilePlaceInFileTree() {
        guard SettingsDevice.current != .phone, let path = selection else { return }
        openFolders(above: path)
        fileRevealRequest = FileRevealRequest(path: path, showsHiddenSidebar: false)
    }

    /// Opens the folders above `path` in the file list.
    func openFolders(above path: VaultPath) {
        var foldersAbove: Set<VaultPath> = []
        var folder = path.parent
        while !folder.rawValue.isEmpty {
            foldersAbove.insert(folder)
            folder = folder.parent
        }
        // Written once: each change of the set is stored.
        if !foldersAbove.isSubset(of: expandedFolders) { expandedFolders.formUnion(foldersAbove) }
    }

    /// Lists the folders above `path` for the iPad's and the iPhone's file list, from the vault's root down. A folder's own
    /// row lists it once the row has been on screen, so a file in a folder far down the list had no row to scroll to.
    /// False when a folder no longer holds the file, or cannot be read.
    func listFoldersInFileTree(above path: VaultPath) async -> Bool {
        guard let store else { return false }
        var foldersAbove: [VaultPath] = [], folder = path.parent
        while !folder.rawValue.isEmpty {
            foldersAbove.insert(folder, at: 0)
            folder = folder.parent
        }
        // A file of the root that is gone gets no row, and would be waited for until one of its name is made.
        if foldersAbove.isEmpty, (try? await store.fileExists(path)) == false { return false } // Not to be told: its row is waited for.
        for (position, folder) in foldersAbove.enumerated() {
            let listing = try? await store.children(of: folder, sortedBy: vaultSettings.fileSortOrder) // Its own row reports the error once on screen.
            // Another vault opened meanwhile may have a folder of this name.
            guard let children = listing, !Task.isCancelled, store === self.store else { return false }
            fileTreeContents.setChildren(children, of: folder)
            let next = position + 1 < foldersAbove.count ? foldersAbove[position + 1] : path
            guard children.contains(where: { child in child.path == next }) else { return false }
        }
        return true
    }

    /// Puts the cursor in the Files panel's filter field: the panel shows in place of a search or a plugin's view, and
    /// the root view shows the sidebar (`FileTreeFilter.focusRequest`).
    /// A phone has no filter field: its one search field, which lists matching names first, takes the cursor.
    func requestFileTreeFilter() {
        showFileTree()
        if SettingsDevice.current == .phone { searchFocusRequest += 1 } else { fileTreeContents.filter.requestFocus() }
    }

    /// The Files panel in front in the sidebar, in place of search results and a plugin's view.
    func showFileTree() {
        showSidebarPanel(.files)
    }

    /// A panel of this window's sidebar in front, in place of search results and a plugin's view.
    func showSidebarPanel(_ panel: SidebarPanel) {
        sidebarSearch.query = ""
        choosePanel(panel)
    }

    /// The files as what a phone's search ends on, for a search that no list of the sidebar was in front for (`PhoneSearchStart`).
    func showFileTreeUnderSearch() { choosePanel(.files) }

    private func choosePanel(_ panel: SidebarPanel) {
        sidePanels.show(panel)
        if sidePanels.pluginView != nil { showPluginViewInSidebar(nil) }
    }
}
