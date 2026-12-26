/**
 * File: LibraryCollectionGrid.swift
 * ---------------------------------
 * Layer: UI
 * Description: The library's grid on the iPad and the iPhone, a collection view in SwiftUI's library: what the library
 *              hands it, and its collection view. The Mac's grid stays SwiftUI's own (`LibraryTile`).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 26/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

/// What the grid shows and asks, given again whenever the library draws.
struct LibraryGridInputs {
    let library: LibraryModel
    let folder: VaultPath
    let entries: LibraryEntryPresentation
    /// The folder's files and folders in the order shown.
    let items: [VaultEntry]
    let sortOrder: FileSortOrder
    let selection: LibrarySelection
    /// The least width of a column, at the text size.
    let minimumTileWidth: CGFloat
    let artworkHeight: CGFloat
    /// The grid's columns on either side of a display's fold, nil when none runs down it.
    let columnsBesideFold: [FoldedGridColumn]?
    /// Whether the first tile of a row is at its right, as in a language written from right to left.
    var isRightToLeft = false
    /// The side the vault's notes are laid out from, and so the pages of their tiles.
    var vaultSide = LayoutDirection.leftToRight
    let actions: LibraryGridActions
    var noteIcons: NoteIconCatalog?
    var menuSurroundings = VaultEntryMenuSurroundings()
}

/// What the grid asks of the library.
struct LibraryGridActions {
    let open: (VaultEntry) -> Void
    /// A tap on a tile while several are chosen.
    let toggleChoice: (VaultEntry) -> Void
    /// Opens Finder's folder popover over a tile, whose frame is in the grid's visible area.
    let customizeFolder: (VaultEntry, _ tileFrame: CGRect) -> Void
    let drops: LibraryDropActions
    /// Told while a drag is held over the grid's own folder, outside its folder tiles.
    let setDropTargeted: (Bool) -> Void
}

/// The grid as a view of the library. Its cells are reused, so a row that scrolls on screen fills views that are there
/// already (HUNT-391, HUNT-392).
struct LibraryCollectionGrid: UIViewRepresentable {
    let inputs: LibraryGridInputs

    func makeCoordinator() -> LibraryGridController { LibraryGridController() }

    func makeUIView(context: Context) -> UICollectionView { context.coordinator.makeCollectionView() }

    func updateUIView(_ collectionView: UICollectionView, context: Context) {
        let environment = context.environment
        var inputs = inputs
        inputs.noteIcons = environment.noteIcons
        inputs.isRightToLeft = environment.layoutDirection == .rightToLeft
        inputs.vaultSide = environment.vaultSide
        inputs.menuSurroundings = VaultEntryMenuSurroundings(environment)
        let sizing = LibraryGridTileSizing(artworkHeight: inputs.artworkHeight, dynamicTypeSize: environment.dynamicTypeSize,
                                           legibilityWeight: environment.legibilityWeight, displayScale: environment.displayScale)
        context.coordinator.show(inputs, sizing: sizing, accentColor: Color.accentColor.resolve(in: environment))
    }

    static func dismantleUIView(_ collectionView: UICollectionView, coordinator: LibraryGridController) {
        coordinator.endShowing()
    }
}
#endif
