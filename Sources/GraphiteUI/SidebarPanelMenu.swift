/**
 * File: SidebarPanelMenu.swift
 * ----------------------------
 * Layer: UI
 * Description: The options menu (•••) of the list the sidebar shows: the sort order and nested tags of Tags, the sort
 *              order of Properties, New Group of Bookmarks, Today of the calendar, and the file list's commands; on a
 *              phone every list's menu also starts something new, after the list's own items, and the file list's lists
 *              the sort orders in place.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.3
 * Date: 04/12/2026
 */

import SwiftUI
import GraphiteCore

/// The options of the list shown, as each Obsidian sidebar view has its own.
struct SidebarPanelMenu<FileItems: View>: View {
    let panel: SidebarPanel
    let overview: VaultOverviewModel
    /// On a phone, opens the New picker (notebook, canvas, base, daily note, scan, photos, import, folder), whose button
    /// left the file list's top bar for the New Note at its bottom; nil elsewhere.
    let showNewItemPicker: (() -> Void)?
    /// Shows today in the calendar panel.
    let showToday: () -> Void
    /// The file list's commands (`FileExplorerMenuItems`).
    @ViewBuilder let fileItems: () -> FileItems
    @AppStorage(SidebarPanelSettingKey.tagSortOrder) private var tagSortOrder = VaultListSortOrder.frequencyDescending
    @AppStorage(SidebarPanelSettingKey.showsNestedTags) private var showsNestedTags = true
    @AppStorage(SidebarPanelSettingKey.propertySortOrder) private var propertySortOrder = VaultListSortOrder.frequencyDescending

    var body: some View {
        switch panel {
        case .tags:
            Picker("Sort Order", selection: $tagSortOrder) {
                ForEach(VaultListSortOrder.allCases) { sortOrder in Text(sortOrder.title(naming: "Tag")).tag(sortOrder) }
            }
            .pickerStyle(.menu)
            Toggle("Show Nested Tags", systemImage: "list.bullet.indent", isOn: $showsNestedTags)
        case .properties:
            Picker("Sort Order", selection: $propertySortOrder) {
                ForEach(VaultListSortOrder.allCases) { sortOrder in Text(sortOrder.title(naming: "Property")).tag(sortOrder) }
            }
            .pickerStyle(.menu)
        case .bookmarks:
            Button("New Group…", systemImage: "rectangle.stack.badge.plus") {
                overview.newBookmarkTitle = ""
                overview.isCreatingBookmarkGroup = true
            }
        case .files:
            if let showNewItemPicker { Button("New…", systemImage: "plus", action: showNewItemPicker) }
            fileItems()
        case .calendar:
            Button("Today", systemImage: "calendar.circle", action: showToday)
        }
        if Self.endsWithNewItemPicker(panel: panel, hasNewItemPicker: showNewItemPicker != nil), let showNewItemPicker {
            Divider()
            Button("New…", systemImage: "plus", action: showNewItemPicker)
        }
    }

    /// Whether the menu ends with New…, the vault's own item that the Files tab's menu starts with: on a phone, where the
    /// list has no New button of its own, every tab's menu offers it, the tab's own items first. Daily Notes showed only Today
    /// and Tags and Properties only a sort order, so what ••• offered changed from tab to tab (iPhone review, 2026-12-03).
    static func endsWithNewItemPicker(panel: SidebarPanel, hasNewItemPicker: Bool) -> Bool {
        hasNewItemPicker && panel != .files
    }
}

/// The file list's sort order and folder commands, shown in the sidebar's options menu. A view of its own, so opening a
/// note or folding a folder updates these items and not the whole file list.
struct FileExplorerMenuItems: View {
    @Bindable var workspace: WorkspaceModel
    /// On a phone the orders are listed in the menu itself, one tap away, as the Files app lists them: the sort button
    /// beside the name filter left with the filter.
    let listsSortOrdersInPlace: Bool
    /// Whether the menu starts Select, which picks several files to move or delete together: the iPad's.
    var offersSelect = false

    var body: some View {
        if offersSelect {
            Button("Select", systemImage: "checkmark.circle") {
                workspace.searchQuery = ""
                workspace.pickedSidebarFiles = []
            }
        }
        if listsSortOrdersInPlace {
            sortOrderPicker.pickerStyle(.inline)
        } else {
            sortOrderPicker.pickerStyle(.menu)
        }
        Button("Reveal Current File", systemImage: "scope") { workspace.revealCurrentFile() }
            .disabled(workspace.selection == nil)
        Button("Collapse All", systemImage: "arrow.down.right.and.arrow.up.left") {
            withAnimation(GraphiteMotion.animation(for: .control)) { workspace.collapseAllFolders() }
        }
            .disabled(workspace.expandedFolders.isEmpty)
        // Plugins' actions on several files at once (`files-menu`).
        if workspace.communityPlugins.isRuntimeRunning && workspace.communityPlugins.hasFileMenuItems {
            Button("Pick Files for Plugins…", systemImage: "checkmark.circle") {
                workspace.searchQuery = ""
                workspace.pickedSidebarFiles = []
            }
        }
    }

    private var sortOrderPicker: some View {
        Picker("Sort Order", selection: workspace.fileSortOrderBinding) {
            ForEach(FileSortOrder.allCases) { sortOrder in Text(sortOrder.title).tag(sortOrder) }
        }
    }
}
