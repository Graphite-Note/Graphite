/**
 * File: LibraryViewGrid.swift
 * ---------------------------
 * Layer: UI
 * Description: The tiles of the library's folder: a collection view on the iPad and the iPhone, SwiftUI's lazy grid on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

extension LibraryView {
    /// The folder's tiles, in as many columns as fit.
    var grid: some View {
        let minimumColumnWidth = tileWidth
        return tiles
        // Each folder scrolls from its top, whatever the folder before it was scrolled to.
        .id(library.folder)
        .onGeometryChange(for: Int?.self) { geometry in
            guard DisplayFoldLayout.hasFoldDownTheMiddle(DisplayFolds.activeDivisions(in: geometry), widthPoints: geometry.size.width)
            else { return nil }
            return DisplayFoldLayout.columnCount(availableWidthPoints: geometry.size.width - 2 * Self.gridPaddingPoints,
                                                 minimumColumnWidthPoints: minimumColumnWidth, spacingPoints: Self.columnSpacingPoints,
                                                 isDividedByFold: true)
        } action: { columnCount in columnCountOverFold = columnCount }
        .modifier(LibraryDropRing(isTargeted: isDropTargeted))
    }

    #if os(iOS)
    /// A collection view, whose cells are reused as the folder scrolls (`LibraryGridController`).
    private var tiles: some View {
        LibraryCollectionGrid(inputs: LibraryGridInputs(
            library: library, entries: entries, items: library.items, sortOrder: vault.sortOrder, selection: selection, minimumTileWidth: tileWidth,
            artworkHeight: LibraryTileSize.artworkHeight(textScale: textScale), columnCountOverFold: columnCountOverFold,
            actions: LibraryGridActions(open: { entry in open(entry) }, toggleChoice: { entry in choose(entry, with: .toggle) },
                                        customizeFolder: { entry, tileFrame in
                                            customizedFolder = LibraryCustomizedFolder(path: entry.path, tileFrame: tileFrame)
                                        },
                                        drops: dropActions, setDropTargeted: { isTargeted in
                                            if isDropTargeted != isTargeted { isDropTargeted = isTargeted }
                                        })))
            .popover(item: $customizedFolder, attachmentAnchor: .rect(.rect(customizedFolder?.tileFrame ?? .zero))) { customized in
                LibraryFolderCustomization(folder: customized.path, folderName: entries.displayName(customized.path), library: library,
                                           findPictures: actions.findPictures)
            }
            // Under the home indicator and, on a phone held sideways, beside the display's cutout, as a scroll view lies.
            .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
    }
    #else
    private var tiles: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: LibraryGridColumns.rowSpacingPoints) {
                    ForEach(library.items) { entry in tile(for: entry) }
                }
                .padding(Self.gridPaddingPoints)
            }
            // The arrow keys and type-select bring the tile they reach into view.
            .onChange(of: selection.focusPath) { _, focusPath in
                if let focusPath { withAnimation(GraphiteMotion.commandAnimation(for: .control)) { scrollProxy.scrollTo(focusPath) } }
            }
        }
        .modifier(LibraryGridDragContainer(entries: entries, chosenRawPaths: selection.chosenPaths.map(\.rawValue)))
        .modifier(LibraryDropDestination(folder: library.folder, actions: dropActions, isTargeted: $isDropTargeted))
    }

    /// As many columns as tiles fit; over a fold an even number, so the fold falls between
    /// two columns rather than through a row of tiles.
    private var gridColumns: [GridItem] {
        let column = GridItem(columnCountOverFold == nil ? .adaptive(minimum: tileWidth, maximum: tileWidth * LibraryGridColumns.maximumWidthShare)
                                                         : .flexible(minimum: tileWidth, maximum: tileWidth * LibraryGridColumns.maximumWidthShare),
                              spacing: Self.columnSpacingPoints, alignment: .top)
        return Array(repeating: column, count: columnCountOverFold ?? 1)
    }

    private func tile(for entry: VaultEntry) -> some View {
        LibraryTile(entry: entry, library: library, entries: entries, sortOrder: vault.sortOrder, selection: tileSelection(of: entry), open: { open(entry) },
                    choose: { gesture in choose(entry, with: gesture) }, dropActions: dropActions, findPictures: actions.findPictures,
                    renaming: naming.renamingPath == entry.path ? renaming(of: entry) : nil)
            .onAppear { library.tileAppeared(entry) }
            .onDisappear { library.tileDisappeared(entry) }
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

#if os(iOS)
/// A folder being customized, and where its tile was when it was asked for.
struct LibraryCustomizedFolder: Identifiable {
    let path: VaultPath
    let tileFrame: CGRect
    var id: VaultPath { path }
}
#endif
