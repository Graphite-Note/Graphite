/**
 * File: LibraryViewSelection.swift
 * --------------------------------
 * Layer: UI
 * Description: Choosing several of the library's tiles: what each tile shows of the choice, what a click or tap does to it,
 *              the bar over the grid while choosing, and the Mac's highlight, which a plain click moves as in the Finder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore

extension LibraryView {
    func tileSelection(of entry: VaultEntry) -> LibraryTileSelection {
        guard selection.isSelecting else { return selection.isChosen(entry.path) ? .highlighted : .notSelecting }
        return selection.isChosen(entry.path) ? .chosen : .unchosen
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
        let chosenEntries = library.items.filter { entry in selection.isChosen(entry.path) }
        let shareLocations: [URL]? = chosenEntries.contains(where: \.isDirectory) ? nil : chosenEntries.compactMap { entry in entries.fileLocation(entry.path) }
        return LibrarySelectionHeader(
            content: LibrarySelectionBarContent(chosenCount: selection.chosenCount,
                                                hasChosenAll: selection.hasChosenAll(listedCount: library.items.count),
                                                shareLocations: shareLocations),
            actions: LibrarySelectionBarActions(
                toggleSelectAll: { toggleSelectAll() },
                duplicate: {
                    actions.duplicateItems(chosenPaths)
                    selection.end()
                },
                move: { actions.requestMove(chosenPaths) },
                delete: { requestDeletionOfChosenTiles() },
                done: { selection.end() }),
            usesMenu: horizontalSizeClass == .compact)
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
