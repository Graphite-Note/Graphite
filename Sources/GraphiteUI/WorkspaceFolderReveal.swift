/**
 * File: WorkspaceFolderReveal.swift
 * ---------------------------------
 * Layer: UI
 * Description: Showing a file or a folder in the sidebar's file tree, as Reveal current file, Reveal in Sidebar, a
 *              folder search result and the file tree's filter ask, and asking for the Files panel's filter field.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 09/12/2026
 */

import Foundation
import GraphiteCore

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
        var folder = path.parent
        while !folder.rawValue.isEmpty {
            expandedFolders.insert(folder)
            folder = folder.parent
        }
        fileRevealRequest = FileRevealRequest(path: path)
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

    /// A panel of the sidebar in front, in place of search results and a plugin's view.
    func showSidebarPanel(_ panel: SidebarPanel) {
        deviceDefaults.set(panel.rawValue, forKey: SidebarPanelSettingKey.panel)
        searchQuery = ""
        communityPlugins.shownSidebarViewIdentifier = nil
    }
}
