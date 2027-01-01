/**
 * File: LibraryViewGrid.swift
 * ---------------------------
 * Layer: UI
 * Description: The tiles of the library's folder: a collection view on the iPad and the iPhone, a scroll view
 *              of AppKit's on the Mac, both with tiles that are reused.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

extension LibraryView {
    /// The folder's tiles, in as many columns as fit.
    var grid: some View {
        tiles
            // Each folder scrolls from its top, whatever the folder before it was scrolled to.
            .id(library.folder)
            .modifier(LibraryDropRing(isTargeted: isDropTargeted))
    }

    #if os(iOS)
    /// A collection view, whose cells are reused as the folder scrolls (`LibraryGridController`).
    private var tiles: some View {
        let minimumColumnWidth = tileWidth
        return LibraryCollectionGrid(inputs: LibraryGridInputs(
            library: library, folder: library.folder, entries: entries, items: library.items, sortOrder: vault.sortOrder, selection: selection, minimumTileWidth: tileWidth,
            artworkHeight: LibraryTileSize.artworkHeight(textScale: textScale), columnsBesideFold: columnsBesideFold,
            actions: LibraryGridActions(open: { entry in open(entry) }, toggleChoice: { entry in choose(entry, with: .toggle) },
                                        customizeFolder: { entry, tileFrame in
                                            customizedFolder = LibraryCustomizedFolder(path: entry.path, tileFrame: tileFrame)
                                        },
                                        drops: dropActions, setDropTargeted: { isTargeted in
                                            if isDropTargeted != isTargeted { isDropTargeted = isTargeted }
                                        })))
            .modifier(LibraryFolderPopover(customizedFolder: $customizedFolder, library: library, entries: entries, findPictures: actions.findPictures))
            // Under the home indicator and, on a phone held sideways, beside the display's cutout, as a scroll view lies.
            .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
            .onGeometryChange(for: [FoldedGridColumn]?.self) { geometry in
                LibraryGridColumns.besideFold(in: DisplayFolds.activeDivisions(in: geometry), gridWidth: geometry.size.width,
                                              minimumTileWidth: minimumColumnWidth)
            } action: { columns in columnsBesideFold = columns }
    }
    #else
    /// A scroll view whose tiles are reused as the folder scrolls (`MacLibraryGridView`).
    private var tiles: some View {
        MacLibraryGrid(inputs: MacLibraryGridInputs(
            library: library, folder: library.folder, entries: entries, items: library.items, sortOrder: vault.sortOrder, selection: selection,
            minimumTileWidth: tileWidth, textScale: textScale, renaming: renaming,
            actions: MacLibraryGridActions(open: { entry in open(entry) }, choose: { entry, gesture in choose(entry, with: gesture) },
                                           customizeFolder: { entry, tileFrame in
                                               customizedFolder = LibraryCustomizedFolder(path: entry.path, tileFrame: tileFrame)
                                           },
                                           chosenItemsMenu: { entry in chosenItemsMenu(of: entry) },
                                           creationMenu: { emptySpaceMenu.items.items },
                                           drops: dropActions, setDropTargeted: { isTargeted in
                                               if isDropTargeted != isTargeted { isDropTargeted = isTargeted }
                                           })), dropping: gridDropping)
            .onDrop(of: LibraryDropReader.acceptedTypes, delegate: gridDropping)
            .modifier(LibraryFolderPopover(customizedFolder: $customizedFolder, library: library, entries: entries, findPictures: actions.findPictures))
            // Under the window's toolbar, as a scroll view of SwiftUI's lies.
            .ignoresSafeArea(.container, edges: .vertical)
    }

    /// The tile renamed in place, if it is listed here.
    private var renaming: (path: VaultPath, field: LibraryTileRenaming)? {
        library.items.first { entry in entry.path == naming.renamingPath }.map { entry in (entry.path, renaming(of: entry)) }
    }

    /// The field that renames `entry` in its tile; the renamed tile stays highlighted, as in the Finder, so Return or ⌘↓
    /// acts on it next, and the grid takes the keyboard back.
    private func renaming(of entry: VaultEntry) -> LibraryTileRenaming {
        naming.renaming(of: entry, namesInFolder: library.items.map(\.path.name), rename: actions.renameItem) { renamedPath in
            gridClickCount += 1
            if let renamedPath { selection.apply(.replace, to: renamedPath, among: [renamedPath]) }
        }
    }
    #endif
}

/// A folder being customized, and where its tile was when it was asked for.
struct LibraryCustomizedFolder: Identifiable {
    let path: VaultPath
    let tileFrame: CGRect
    var id: VaultPath { path }
}

/// Finder's folder popover over the tile of the folder being customized.
private struct LibraryFolderPopover: ViewModifier {
    @Binding var customizedFolder: LibraryCustomizedFolder?
    let library: LibraryModel
    let entries: LibraryEntryPresentation
    let findPictures: (String) async -> [VaultPath]

    func body(content: Content) -> some View {
        content.popover(item: $customizedFolder, attachmentAnchor: .rect(.rect(customizedFolder?.tileFrame ?? .zero))) { customized in
            LibraryFolderCustomization(folder: customized.path, folderName: entries.displayName(customized.path), library: library, findPictures: findPictures)
        }
    }
}
