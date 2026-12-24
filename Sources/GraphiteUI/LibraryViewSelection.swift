/**
 * File: LibraryViewSelection.swift
 * --------------------------------
 * Layer: UI
 * Description: Choosing several of the library's tiles: what each tile shows of the choice, what a click or tap does to it,
 *              the bar over the grid while choosing, and the Mac's highlight, which a plain click moves as in the Finder.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

extension LibraryView {
    func tileSelection(of entry: VaultEntry) -> LibraryTileSelection {
        LibraryTileSelection(of: entry.path, in: selection)
    }

    /// A click or tap that chooses a tile; outside selection, a ⌘-click or ⇧-click starts it, as the Finder does, and a
    /// plain click on the Mac highlights the tile alone.
    func choose(_ entry: VaultEntry, with gesture: LibrarySelection.Gesture) {
        #if os(macOS)
        gridClickCount += 1
        if gesture == .replace, !selection.isSelecting {
            selection.apply(.replace, to: entry.path, among: library.items.map(\.path))
            return
        }
        #endif
        if !selection.isSelecting { selection.begin() }
        selection.apply(gesture, to: entry.path, among: library.items.map(\.path))
    }

    /// The chosen tiles in the order shown.
    var chosenPaths: [VaultPath] { selection.chosenPaths(in: library.items.map(\.path)) }

    /// After the folder is listed again: tiles that are gone (moved, deleted, renamed) leave the
    /// choice, and choosing ends once everything chosen has gone.
    func keepChosenTilesListed() {
        guard selection.chosenCount > 0 else { return }
        selection.keepListed(library.items.map(\.path))
        if selection.isSelecting, selection.chosenCount == 0 { selection.end() }
    }

    var selectionHeader: some View {
        LibrarySelectionHeader(content: selectionBarContent, actions: selectionBarActions, usesMenu: horizontalSizeClass == .compact)
    }

    /// The menu of `entry`'s tile when it is one of several chosen or highlighted, for all of them, as the file list's; nil
    /// for a tile with a menu of its own.
    func chosenItemsMenu(of entry: VaultEntry) -> LibrarySelectionMenuItems? {
        #if os(macOS)
        guard selection.chosenCount > 1, selection.isChosen(entry.path) else { return nil }
        return LibrarySelectionMenuItems(content: selectionBarContent, actions: selectionBarActions,
                                         deletionTitle: VaultEntryAction.macDeletionTitle(method: vault.deletionMethod))
        #else
        return nil
        #endif
    }

    private var selectionBarContent: LibrarySelectionBarContent {
        let chosenEntries = library.items.filter { entry in selection.isChosen(entry.path) }
        return LibrarySelectionBarContent(chosenCount: selection.chosenCount,
                                          hasChosenAll: selection.hasChosenAll(listedCount: library.items.count),
                                          canShare: !chosenEntries.isEmpty && !chosenEntries.contains(where: \.isDirectory))
    }

    private var selectionBarActions: LibrarySelectionBarActions {
        LibrarySelectionBarActions(
            toggleSelectAll: { toggleSelectAll() },
            share: { actions.shareFiles(chosenPaths) },
            duplicate: {
                actions.duplicateItems(chosenPaths)
                selection.end()
            },
            move: { actions.requestMove(chosenPaths) },
            delete: { requestDeletionOfChosenTiles() },
            done: { selection.end() })
    }

    private func toggleSelectAll() {
        if selection.hasChosenAll(listedCount: library.items.count) {
            selection.deselectAll()
        } else {
            selection.selectAll(of: library.items.map(\.path))
        }
    }

    private func requestDeletionOfChosenTiles() {
        if vault.confirmsDeletion { isConfirmingDeletion = true } else { actions.deleteItems(chosenPaths) }
    }
}
