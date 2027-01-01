/**
 * File: MacLibraryGridTestHost.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The library's grid of the Mac in a window of its own, with a library whose previews the test makes, for the
 *              tests of its tiles.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// The grid of a made-up vault's root folder, without the library's own views around it.
@MainActor
final class MacLibraryGridTestHost {
    /// What the grid asked of the library.
    @MainActor
    final class Asked {
        var opened: [VaultPath] = []
        var choices: [LibrarySelection.Gesture] = []
        var customized: [(folder: VaultPath, tileFrame: CGRect)] = []
        var drops: [(providers: [NSItemProvider], folder: VaultPath)] = []
        var isDropTargeted = false
        var savedEdits: [VaultPath] = []
        var bookmarkedPrefix = "Tile 01"
    }

    let workspace: WorkspaceModel
    let library = LibraryModel()
    let asked = Asked()
    let scrollView = MacLibraryGridScrollView()
    let window: SilentKeyWindow
    let dropping = MacLibraryGridDropping()
    var selection = LibrarySelection()
    var isRightToLeft = false
    var renaming: (path: VaultPath, field: LibraryTileRenaming)?
    private var sortOrder = FileSortOrder.alphabetical
    private let source: LibraryModel.Source

    var grid: MacLibraryGridView { scrollView.gridView }

    init(workspace: WorkspaceModel, size: CGSize, renderPreview: @escaping @Sendable (VaultPath, Int) async -> LibraryTilePreview) async throws {
        self.workspace = workspace
        let store = try XCTUnwrap(workspace.store)
        source = LibraryModel.Source(vaultIdentifier: UUID(), store: store, finderAttributes: FinderFolderAttributes(root: store.root),
                                     renderPreview: renderPreview)
        await library.reload(source: source, sortOrder: .alphabetical)
        window = SilentKeyWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        dropping.grid = grid
        window.showInvisibly()
        update()
    }

    func close() {
        grid.endShowing()
        window.close()
    }

    /// Lists the folder again, as after a change of its files or of the sort order.
    func listAgain(sortOrder newSortOrder: FileSortOrder = .alphabetical) async {
        sortOrder = newSortOrder
        await library.reload(source: source, sortOrder: newSortOrder)
        update()
    }

    /// Hands the grid what the library shows now, as a SwiftUI update does.
    func update() {
        let asked = asked, presentation = workspace.libraryEntryPresentation { _, _ in }
        let entries = LibraryEntryPresentation(displayName: presentation.displayName, isBookmarked: { path in path.name.hasPrefix(asked.bookmarkedPrefix) },
                                               menu: presentation.menu, accessibilityActions: presentation.accessibilityActions,
                                               fileLocation: presentation.fileLocation, saveEdits: { path in asked.savedEdits.append(path) })
        let actions = MacLibraryGridActions(open: { entry in asked.opened.append(entry.path) },
                                            choose: { [weak self] entry, gesture in self?.choose(entry.path, gesture) },
                                            customizeFolder: { entry, tileFrame in asked.customized.append((entry.path, tileFrame)) },
                                            chosenItemsMenu: { _ in nil }, creationMenu: { [] },
                                            drops: LibraryDropActions(receive: { providers, folder in
                                                asked.drops.append((providers, folder))
                                                return true
                                            }), setDropTargeted: { isTargeted in asked.isDropTargeted = isTargeted })
        let inputs = MacLibraryGridInputs(library: library, folder: library.folder, entries: entries, items: library.items, sortOrder: sortOrder,
                                          selection: selection, minimumTileWidth: 140, textScale: 1, renaming: renaming, actions: actions,
                                          isRightToLeft: isRightToLeft)
        grid.show(inputs, displayScale: 2, accentColor: Color.blue.resolve(in: EnvironmentValues()))
        layOut()
    }

    func layOut() { window.layoutIfNeeded() }

    func choose(_ path: VaultPath, _ gesture: LibrarySelection.Gesture = .toggle) {
        asked.choices.append(gesture)
        selection.apply(gesture, to: path, among: library.items.map(\.path))
        update()
    }

    var scrollHeight: CGFloat { scrollView.contentView.bounds.minY }

    func scroll(to height: CGFloat) {
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: height))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layOut()
    }

    /// The tiles in the part of the grid that is seen, in the folder's order.
    var visibleTiles: [MacLibraryTile] {
        let positions = Dictionary(uniqueKeysWithValues: library.items.enumerated().map { position, entry in (entry.path, position) })
        return grid.tiles.values.filter { tile in tile.frame.intersects(scrollView.contentView.bounds) }
            .sorted { first, second in (first.entry.flatMap { entry in positions[entry.path] } ?? 0) < (second.entry.flatMap { entry in positions[entry.path] } ?? 0) }
    }

    /// The tile showing a file, which must be on screen.
    func tile(_ rawPath: String, file: StaticString = #filePath, line: UInt = #line) throws -> MacLibraryTile {
        try XCTUnwrap(visibleTiles.first { tile in tile.entry?.path.rawValue == rawPath }, "\(rawPath) is on screen.", file: file, line: line)
    }

    /// Waits until every file on screen shows its preview, and every folder how many items it holds.
    func waitForPreviews() async throws {
        try await waitUntil("the previews on screen are shown") {
            self.visibleTiles.compactMap(\.entry).allSatisfy { entry in entry.isDirectory || self.library.visiblePreviews[entry.path] != nil }
                && self.visibleTiles.allSatisfy { tile in
                    guard let entry = tile.entry, entry.isDirectory else { return true }
                    return tile.caption.words?.subtitle == LibraryTileWording.subtitle(of: entry, in: self.library, sortOrder: self.sortOrder)
                }
        }
        try await waitUntil("the tiles took them") { self.visibleTiles.allSatisfy { tile in tile.artwork.shown != .blankPage } }
    }

    /// The button pressed on a view at a place counted from its top left corner, and let go `movement` further.
    func click(_ view: NSView, count: Int = 1, modifiers: NSEvent.ModifierFlags = [], movement: CGSize = .zero) throws {
        let start = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let end = CGPoint(x: start.x + movement.width, y: start.y + movement.height)
        for (type, place) in [(NSEvent.EventType.leftMouseDown, start), (.leftMouseUp, end)] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: place, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
        }
    }
}
#endif
