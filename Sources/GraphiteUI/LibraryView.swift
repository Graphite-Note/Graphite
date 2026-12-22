/**
 * File: LibraryView.swift
 * -----------------------
 * Layer: UI
 * Description: Library mode's file browser: the folder's files and folders as a grid of pictures, as the Files app
 *              shows them, with an even number of columns over a display's fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.22
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The vault as the Files app shows a folder: one folder at a time, folders as the system's
/// folder symbol and files as pictures of their first page.
struct LibraryView: View {
    let library: LibraryModel
    let vault: LibraryVault
    let actions: LibraryActions
    let entries: LibraryEntryPresentation
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.libraryWindowActions) private var windowActions
    @State private var isDropTargeted = false
    /// The tiles chosen or highlighted, the deletion asked for and the clicks, shared with LibraryViewSelection.swift.
    @State var selection = LibrarySelection()
    @State var isConfirmingDeletion = false
    @State private var isBackTargeted = false
    /// How many columns the grid has over a display's fold, nil when no fold runs down it.
    @State private var columnCountOverFold: Int?
    /// The tile renamed in place, and a count each click on a tile raises so the grid takes the keyboard (the Mac's).
    @State private var naming = LibraryTileNaming()
    @State var gridClickCount = 0

    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1

    /// Larger text widens the tiles with it, so names keep their line length and a column still fits.
    private var tileWidth: CGFloat { (horizontalSizeClass == .compact ? 110 : 140) * min(textScale, LibraryTile.maximumTextScale) }
    private nonisolated static let gridPaddingPoints: CGFloat = 20
    private nonisolated static let columnSpacingPoints: CGFloat = 20

    /// As many columns as tiles fit; over a fold an even number, so the fold falls between
    /// two columns rather than through a row of tiles.
    private var gridColumns: [GridItem] {
        let column = GridItem(columnCountOverFold == nil ? .adaptive(minimum: tileWidth, maximum: tileWidth * 1.3)
                                                         : .flexible(minimum: tileWidth, maximum: tileWidth * 1.3),
                              spacing: Self.columnSpacingPoints, alignment: .top)
        return Array(repeating: column, count: columnCountOverFold ?? 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            barOverGrid
            // A folder's tiles fade in as they are listed; the ones before it are gone at once, so none can be tapped by mistake.
            content.animation(GraphiteMotion.spring(for: .control), value: library.hasListedFolder)
        }
        #if os(macOS)
        // The Finder's way: the folder names the window, and its controls are the toolbar's, with no row of their own.
        .navigationTitle(title(of: library.folder))
        .toolbar { windowToolbarItems }
        .modifier(LibraryGridKeyboard(selection: $selection, inputs: LibraryGridKeyboardInputs(
            library: library, entries: entries, actions: actions, naming: naming, tileWidth: tileWidth, gridPadding: Self.gridPaddingPoints,
            columnSpacing: Self.columnSpacingPoints, clickCount: gridClickCount, open: { entry in open(entry) })))
        #endif
        .task(id: "\(vault.reloadKey)|\(vault.folderListingVersions[library.folder] ?? 0)") {
            await library.reload(source: vault.source, sortOrder: vault.sortOrder)
        }
        .task(id: vault.savedFiles) {
            if let savedPaths = vault.savedFiles.paths { await library.filesWereSaved(savedPaths) }
        }
        // A folder's tile says how many items it holds, which a change inside it may move.
        .onChange(of: vault.folderListingVersions) { library.folderItemCounts.refreshVisibleFolders() }
        .onChange(of: library.items) {
            keepChosenTilesListed()
            naming.keepListed(library.items.map(\.path))
        }
        .onChange(of: library.folder) { selection.end() }
        .confirmationDialog("Delete \(selection.chosenCount) \(selection.chosenCount == 1 ? "Item" : "Items")?",
                            isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { actions.deleteItems(chosenPaths) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(vault.deletionMethod.confirmationExplanation(itemCount: selection.chosenCount))
        }
        .alert(noticeTitle, isPresented: Binding(get: { noticeMessage != nil }, set: { isShown in
            if !isShown { library.dismissFailure() }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(noticeMessage ?? "")
        }
    }

    private var noticeTitle: String {
        switch library.failure {
        case .styleNotSaved: "Folder Look Not Saved"
        case .finderLookNotWritten: "Finder Not Updated"
        case .folderStylesSetAside, .folderStylesUnreadable, .folderUnreadable, nil: "Folder Colors Reset"
        }
    }

    /// What the library tells the person once; a folder it cannot list is shown in place instead.
    private var noticeMessage: String? {
        switch library.failure {
        case .styleNotSaved:
            "Graphite could not write the folder's color to “.obsidian/graphite-folder-styles.json”. The folder is unchanged."
        case .finderLookNotWritten:
            "The folder's look is saved for Graphite, but Finder could not be given it, so Finder still shows the folder as before."
        case .folderStylesSetAside(let keptCopyName):
            "“.obsidian/graphite-folder-styles.json” was not in a form Graphite can read, so it was kept as “\(keptCopyName)” and the folders show plain."
        case .folderStylesUnreadable:
            "“.obsidian/graphite-folder-styles.json” is not in a form Graphite can read, so the folders show plain. The file is left as it is."
        case .folderUnreadable, nil:
            nil
        }
    }

    // MARK: Header

    /// The choosing bar while tiles are chosen, otherwise the folder's own row; the Mac's folder row is the window's toolbar.
    @ViewBuilder private var barOverGrid: some View {
        if selection.isSelecting {
            selectionHeader
        } else {
            #if !os(macOS)
            header
            #endif
        }
    }

    /// One quiet row, as the Files app's bar: back to the enclosing folder, the folder's name,
    /// then the view options and New as plain symbols.
    private var header: some View {
        // The title and the controls share a row while they fit; at large text sizes the title takes a row of its own.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                backButton
                headerTitle(lineLimit: 1).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                headerControls
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    backButton
                    headerTitle(lineLimit: 3)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    headerControls
                }
            }
        }
        .font(.title3)
        .buttonStyle(.borderless)
        .padding(.leading, library.folder.rawValue.isEmpty ? 20 : 8)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
    }

    private func headerTitle(lineLimit: Int) -> some View {
        Text(title(of: library.folder))
            .font(.title2.weight(.bold))
            .lineLimit(lineLimit)
            .accessibilityAddTraits(.isHeader)
    }

    /// Back to the enclosing folder. On the Mac it sits in the toolbar beside the history's Back and Forward, so it is the
    /// Finder's Enclosing Folder (⌘↑), pointing up, rather than a second Back.
    @ViewBuilder private var backButton: some View {
        if !library.folder.rawValue.isEmpty {
            let parentTitle = title(of: library.folder.parent)
            #if os(macOS)
            // A toolbar names its items by their label's title, in VoiceOver and in the overflow menu.
            let (title, symbol, spokenLabel, helpText) = ("Enclosing Folder", "chevron.up", "Enclosing Folder, \(parentTitle)",
                                                          "Enclosing Folder, “\(parentTitle)” (⌘↑)")
            #else
            let (title, symbol, spokenLabel, helpText) = (parentTitle, "chevron.backward", "Back to \(parentTitle)", "Back to \(parentTitle)")
            #endif
            Button {
                Task { await library.show(library.folder.parent) }
            } label: {
                Label(title, systemImage: symbol)
                    .labelStyle(.iconOnly)
                    .frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                    .contentShape(Rectangle())
            }
            .font(.title3.weight(.medium))
            .accessibilityLabel(spokenLabel)
            .help(helpText)
            // Dropping on it moves into the enclosing folder, the way up a level.
            .background { if isBackTargeted { Circle().fill(.fill.secondary) } }
            .modifier(LibraryDropDestination(folder: library.folder.parent, actions: dropActions, isTargeted: $isBackTargeted))
        }
    }

    /// The symbols keep a size a finger can hit; only the title and the tiles follow the text size beyond that.
    @ViewBuilder private var headerControls: some View {
        headerControlButtons.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private var headerControlButtons: some View {
            LibraryWindowButtons()
            viewOptionsMenu
            NewItemButton(firstKind: vault.firstCreatedKind, isEnabled: vault.isPluginEnabled, actions: newItemActions) {
                Image(systemName: "plus")
                    .frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("New")
    }

    /// What the grid shows and in which order.
    private var viewOptionsMenu: some View {
        Menu {
            Button("Select", systemImage: "checkmark.circle") { selection.begin() }
                .disabled(library.items.isEmpty)
            Divider()
            Picker("Show", selection: Binding(get: { library.filter }, set: { filter in library.filter = filter })) {
                ForEach(LibraryFilter.allCases) { filter in Label(filter.title, systemImage: filter.systemImage).tag(filter) }
            }
            Picker("Sort By", selection: Binding(get: { vault.sortOrder }, set: { sortOrder in actions.setSortOrder(sortOrder) })) {
                ForEach(FileSortOrder.allCases) { sortOrder in Text(sortOrder.title).tag(sortOrder) }
            }
            .pickerStyle(.menu)
            // The sidebar held these; in Library mode there is none.
            if let windowActions, horizontalSizeClass != .compact {
                Divider()
                Button("Vaults…", systemImage: "books.vertical", action: windowActions.showVaults)
            }
        } label: {
            Image(systemName: library.filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("View Options")
    }

    private func title(of folder: VaultPath) -> String {
        folder.rawValue.isEmpty ? vault.title : folder.name
    }

    private var newItemActions: NewItemActions {
        let folder = library.folder
        return NewItemActions(directory: folder,
                              create: actions.requestCreation,
                              openDailyNote: actions.openDailyNote,
                              newFolder: { directory in actions.newFolder(directory ?? folder) },
                              importFiles: { sources, directory in actions.importFiles(sources, directory ?? folder) },
                              saveScannedNotebook: actions.saveScannedNotebook,
                              reportProblem: actions.reportProblem,
                              savePicture: actions.savePicture, canTakePhoto: actions.canTakePhoto,
                              importFromNotion: { directory in actions.importFromNotion(directory ?? folder) },
                              createNoteFromTemplate: actions.createNoteFromTemplate)
    }

    // MARK: Grid

    @ViewBuilder private var content: some View {
        if library.failure == .folderUnreadable {
            ContentUnavailableView("Can't Show This Folder", systemImage: "exclamationmark.triangle",
                                   description: Text(Self.unreadableFolderExplanation))
        } else if !library.hasListedFolder {
            ProgressView()
                .controlSize(.large)
                .appearsAfterDelay()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Opening folder")
                .transition(.identity)
        } else if library.items.isEmpty {
            ContentUnavailableView(library.filter == .all ? "Nothing Here Yet" : "Nothing to Show",
                                   systemImage: "square.grid.2x2",
                                   description: Text(emptyFolderExplanation))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .modifier(LibraryDropDestination(folder: library.folder, actions: dropActions, isTargeted: $isDropTargeted))
                .modifier(LibraryDropRing(isTargeted: isDropTargeted))
                .transition(Self.listedContentTransition)
        } else {
            grid.transition(Self.listedContentTransition)
        }
    }

    private static var listedContentTransition: AnyTransition { .asymmetric(insertion: .opacity, removal: .identity) }

    /// The folder's tiles, in as many columns as fit.
    private var grid: some View {
        let minimumColumnWidth = tileWidth
        return ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 28) {
                    ForEach(library.items) { entry in tile(for: entry) }
                }
                .padding(Self.gridPaddingPoints)
            }
            // The arrow keys and type-select bring the tile they reach into view.
            .onChange(of: selection.focusPath) { _, focusPath in
                if let focusPath { withAnimation(GraphiteMotion.commandAnimation(for: .control)) { scrollProxy.scrollTo(focusPath) } }
            }
        }
        // Each folder scrolls from its top, whatever the folder before it was scrolled to.
        .id(library.folder)
        .onGeometryChange(for: Int?.self) { geometry in
            guard DisplayFoldLayout.hasFoldDownTheMiddle(DisplayFolds.activeDivisions(in: geometry), widthPoints: geometry.size.width)
            else { return nil }
            return DisplayFoldLayout.columnCount(availableWidthPoints: geometry.size.width - 2 * Self.gridPaddingPoints,
                                                 minimumColumnWidthPoints: minimumColumnWidth, spacingPoints: Self.columnSpacingPoints,
                                                 isDividedByFold: true)
        } action: { columnCount in columnCountOverFold = columnCount }
        .modifier(LibraryGridDragContainer(entries: entries, chosenRawPaths: selection.chosenPaths.map(\.rawValue)))
        .modifier(LibraryDropDestination(folder: library.folder, actions: dropActions, isTargeted: $isDropTargeted))
        .modifier(LibraryDropRing(isTargeted: isDropTargeted))
    }

    private static let unreadableFolderExplanation =
        "Graphite could not list this folder. It may have been moved, or its files may not be available on this device."

    private var emptyFolderExplanation: String {
        library.filter == .all ? "Create a notebook or a note with New." : "No file in this folder is of this kind."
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

    private var dropActions: LibraryDropActions {
        LibraryDropActions(receive: actions.receiveDrop)
    }

    /// A folder opens in the library; a file opens where the caller decides.
    private func open(_ entry: VaultEntry) {
        if entry.isDirectory {
            Task { await library.show(entry.path) }
        } else {
            actions.openFile(entry.path)
        }
    }
}

extension LibraryFilter {
    var title: String {
        switch self {
        case .all: "All"
        case .notebooks: "Notebooks and PDFs"
        case .notes: "Notes"
        case .pictures: "Pictures and Drawings"
        case .boards: "Canvases and Bases"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.grid.2x2"
        case .notebooks: "book.closed"
        case .notes: "doc.text"
        case .pictures: "photo"
        case .boards: "rectangle.3.group"
        }
    }
}

extension DocumentKind {
    var libraryTitle: String {
        switch self {
        case .markdown: "Note"
        case .pdf: "PDF"
        case .image: "Picture"
        case .media: "Recording"
        case .base: "Base"
        case .canvas: "Canvas"
        case .other: "File"
        }
    }
}

#if os(macOS)
// MARK: The Mac's toolbar

extension LibraryView {
    /// The library's controls in the window's toolbar: the way up to the enclosing folder where the Back of a
    /// navigation bar is, and the view options and New at its end, as the Finder's toolbar holds them. Settings and
    /// finding a file are the app menu's and the toolbar's search field's.
    @ToolbarContentBuilder var windowToolbarItems: some ToolbarContent {
        ToolbarItem(placement: .navigation) { backButton }
        ToolbarItemGroup(placement: .primaryAction) {
            viewOptionsMenu
            NewItemButton(firstKind: vault.firstCreatedKind, isEnabled: vault.isPluginEnabled, actions: newItemActions) {
                Image(systemName: "plus")
            }
            .accessibilityLabel("New")
            .help("New")
        }
    }
}
#endif
