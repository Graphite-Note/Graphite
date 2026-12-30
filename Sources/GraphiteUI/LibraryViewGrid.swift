/**
 * File: LibraryViewGrid.swift
 * ---------------------------
 * Layer: UI
 * Description: The tiles of the library's folder: a collection view on the iPad and the iPhone, SwiftUI's lazy grid on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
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
            .modifier(emptySpaceMenu)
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
            .popover(item: $customizedFolder, attachmentAnchor: .rect(.rect(customizedFolder?.tileFrame ?? .zero))) { customized in
                LibraryFolderCustomization(folder: customized.path, folderName: entries.displayName(customized.path), library: library,
                                           findPictures: actions.findPictures)
            }
            // Under the home indicator and, on a phone held sideways, beside the display's cutout, as a scroll view lies.
            .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
            .onGeometryChange(for: [FoldedGridColumn]?.self) { geometry in
                LibraryGridColumns.besideFold(in: DisplayFolds.activeDivisions(in: geometry), gridWidth: geometry.size.width,
                                              minimumTileWidth: minimumColumnWidth)
            } action: { columns in columnsBesideFold = columns }
    }
    #else
    private var tiles: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: LibraryGridColumns.rowSpacingPoints) {
                    ForEach(library.items) { entry in tile(for: entry) }
                }
                .scrollTargetLayout()
                .padding(Self.gridPaddingPoints)
            }
            .modifier(LibraryGridScrollPlace(folder: library.folder, items: library.items, places: library.scrollPlaces, scrollProxy: scrollProxy))
            // The arrow keys and type-select bring the tile they reach into view.
            .onChange(of: selection.focusPath) { _, focusPath in
                if let focusPath { withAnimation(GraphiteMotion.commandAnimation(for: .control)) { scrollProxy.scrollTo(focusPath) } }
            }
        }
        .modifier(LibraryGridDragContainer(entries: entries, chosenRawPaths: selection.chosenPaths.map(\.rawValue),
                                           noteDragged: { [library] rawPaths in library.draggedRawPaths = Set(rawPaths) }))
        .modifier(LibraryDropDestination(folder: library.folder, actions: dropActions, isTargeted: $isDropTargeted))
    }

    /// As many columns as tiles fit.
    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: tileWidth, maximum: tileWidth * LibraryGridColumns.maximumWidthShare), spacing: Self.columnSpacingPoints,
                  alignment: .top)]
    }

    private func tile(for entry: VaultEntry) -> some View {
        LibraryTile(entry: entry, library: library, entries: entries, sortOrder: vault.sortOrder, selection: tileSelection(of: entry), open: { open(entry) },
                    choose: { gesture in choose(entry, with: gesture) }, dropActions: dropActions, findPictures: actions.findPictures,
                    renaming: naming.renamingPath == entry.path ? renaming(of: entry) : nil, chosenItemsMenu: chosenItemsMenu(of: entry))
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

#if os(macOS)
/// Brings a folder's grid back to the row it was left at, and remembers the row at its top as it is scrolled.
private struct LibraryGridScrollPlace: ViewModifier {
    /// The folder the library shows. A grid that leaves the window is updated once more, with the next folder's tiles.
    let folder: VaultPath
    let items: [VaultEntry]
    let places: LibraryScrollPlaces
    let scrollProxy: ScrollViewProxy
    /// The folder this grid was made for, the only one it answers for.
    @State private var ownFolder: VaultPath

    init(folder: VaultPath, items: [VaultEntry], places: LibraryScrollPlaces, scrollProxy: ScrollViewProxy) {
        self.folder = folder
        self.items = items
        self.places = places
        self.scrollProxy = scrollProxy
        _ownFolder = State(initialValue: folder)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let place = places.place(in: ownFolder) { scrollProxy.scrollTo(place.topTile, anchor: .top) }
            }
            .onScrollTargetVisibilityChange(idType: VaultPath.self) { shownPaths in
                guard folder == ownFolder else { return }
                let shownPaths = Set(shownPaths)
                guard let topTile = items.first(where: { entry in shownPaths.contains(entry.path) })?.path else { return }
                places.remember(topTile == items.first?.path ? nil : LibraryScrollPlace(topTile: topTile, distanceBelowTileTop: 0), in: ownFolder)
            }
    }
}
#endif
