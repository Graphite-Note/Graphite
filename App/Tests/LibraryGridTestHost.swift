/**
 * File: LibraryGridTestHost.swift
 * -------------------------------
 * Layer: Tests
 * Description: The library's grid by itself in a window, for hosted tests: a made-up folder, previews the test chooses, and
 *              a record of what the grid asks of the library.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 26/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

/// The grid of one folder of a made-up vault, listed by a library whose previews the test makes, so a file can be "In
/// iCloud" without a cloud.
@MainActor
final class LibraryGridTestHost {
    /// What the grid asked of the library.
    @MainActor
    final class Asked {
        var opened: [VaultPath] = []
        var customized: [(folder: VaultPath, tileFrame: CGRect)] = []
        var drops: [(providers: [NSItemProvider], folder: VaultPath)] = []
        var isDropTargeted = false
        var isBookmarked: (VaultPath) -> Bool = { _ in false }
    }

    let workspace: WorkspaceModel
    let library = LibraryModel()
    let asked = Asked()
    let grid = LibraryGridController()
    let collectionView: UICollectionView
    let window: UIWindow
    private(set) var selection = LibrarySelection()
    var accentColor = Color.blue
    var isRightToLeft = false
    /// The grid's columns beside a display's fold, nil for a flat one.
    var columnsBesideFold: [FoldedGridColumn]?
    private let source: LibraryModel.Source

    /// Lists the root of the open vault of `workspace` and shows it in a window of `size`.
    init(workspace: WorkspaceModel, size: CGSize, renderPreview: @escaping @Sendable (VaultPath, Int) async -> LibraryTilePreview) async throws {
        self.workspace = workspace
        let store = try XCTUnwrap(workspace.store)
        source = LibraryModel.Source(vaultIdentifier: UUID(), store: store, finderAttributes: FinderFolderAttributes(root: store.root),
                                     renderPreview: renderPreview)
        await library.reload(source: source, sortOrder: .alphabetical)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let controller = UIViewController()
        window.rootViewController = controller
        collectionView = grid.makeCollectionView()
        collectionView.frame = controller.view.bounds
        controller.view.backgroundColor = .systemBackground
        controller.view.addSubview(collectionView)
        window.makeKeyAndVisible()
        update()
    }

    /// Lists the folder again, as after a change of its files or of the sort order.
    func listAgain(sortOrder: FileSortOrder = .alphabetical) async {
        await library.reload(source: source, sortOrder: sortOrder)
        update()
    }

    func close() {
        grid.endShowing()
        window.isHidden = true
        window.rootViewController = nil
    }

    /// Hands the grid what the library shows now, as a SwiftUI update does.
    func update() {
        let asked = asked, workspace = workspace
        let presentation = workspace.libraryEntryPresentation { _, _ in }
        let entries = LibraryEntryPresentation(displayName: presentation.displayName, isBookmarked: { path in asked.isBookmarked(path) },
                                               menu: presentation.menu, accessibilityActions: presentation.accessibilityActions,
                                               fileLocation: presentation.fileLocation)
        let actions = LibraryGridActions(open: { entry in asked.opened.append(entry.path) }, toggleChoice: { [weak self] entry in self?.choose(entry.path) },
                                         customizeFolder: { entry, tileFrame in asked.customized.append((entry.path, tileFrame)) },
                                         drops: LibraryDropActions(receive: { providers, folder in
                                             asked.drops.append((providers, folder))
                                             return true
                                         }), setDropTargeted: { isTargeted in asked.isDropTargeted = isTargeted })
        let inputs = LibraryGridInputs(library: library, folder: library.folder, entries: entries, items: library.items, sortOrder: .alphabetical, selection: selection,
                                       minimumTileWidth: 140, artworkHeight: LibraryTileSize.baseArtworkHeightPoints, columnsBesideFold: columnsBesideFold,
                                       isRightToLeft: isRightToLeft, actions: actions,
                                       menuSurroundings: VaultEntryMenuSurroundings(supportsMultipleWindows: true))
        let sizing = LibraryGridTileSizing(artworkHeight: inputs.artworkHeight, dynamicTypeSize: .large, legibilityWeight: .regular,
                                           displayScale: window.traitCollection.displayScale)
        grid.show(inputs, sizing: sizing, accentColor: accentColor.resolve(in: EnvironmentValues()))
        layOut()
    }

    func layOut() {
        window.setNeedsLayout()
        window.layoutIfNeeded()
        collectionView.layoutIfNeeded()
        for cell in cells {
            cell.updatePropertiesIfNeeded()
            cell.artworkView.updatePropertiesIfNeeded()
            cell.layoutIfNeeded()
        }
    }

    func beginSelecting() {
        selection.begin()
        update()
    }

    func endSelecting() {
        selection.end()
        update()
    }

    func choose(_ path: VaultPath) {
        selection.apply(.toggle, to: path, among: library.items.map(\.path))
        update()
    }

    /// The cells on screen. The collection view lists rows it has made ready below the screen among its visible cells too, and
    /// tells the library of those only as they come on screen.
    var cells: [LibraryGridCell] {
        collectionView.visibleCells.compactMap { cell in cell as? LibraryGridCell }.filter { cell in cell.frame.intersects(collectionView.bounds) }
    }

    /// The cell showing a file, which must be on screen.
    func cell(_ rawPath: String, file: StaticString = #filePath, line: UInt = #line) throws -> LibraryGridCell {
        try XCTUnwrap(cells.first { cell in cell.entry?.path.rawValue == rawPath }, "\(rawPath) is on screen.", file: file, line: line)
    }

    func entry(_ rawPath: String) throws -> VaultEntry {
        try XCTUnwrap(library.items.first { entry in entry.path.rawValue == rawPath }, rawPath)
    }

    func scroll(to offset: CGFloat) {
        let bottom = max(collectionView.contentSize.height + collectionView.adjustedContentInset.bottom - collectionView.bounds.height, 0)
        collectionView.contentOffset.y = min(max(offset, -collectionView.adjustedContentInset.top), bottom)
        layOut()
    }

    func scrollToEnd() {
        // Rows are measured as they come near, so the end moves a little while it is approached.
        for _ in 0..<4 { scroll(to: .greatestFiniteMagnitude) }
    }
}
#endif
