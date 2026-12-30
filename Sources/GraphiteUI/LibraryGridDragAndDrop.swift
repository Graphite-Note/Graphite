/**
 * File: LibraryGridDragAndDrop.swift
 * ----------------------------------
 * Layer: UI
 * Description: Dragging tiles out of the library's grid on the iPad and the iPhone, one or every chosen one, and dropping
 *              on its folder tiles and on the folder it shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

// MARK: Dragging out

extension LibraryGridController: UICollectionViewDragDelegate {
    /// A drag that starts on a chosen tile carries every chosen tile, the one under the finger first.
    func draggedEntries(from entry: VaultEntry) -> [VaultEntry] {
        guard let inputs, inputs.selection.isChosen(entry.path) else { return [entry] }
        return [entry] + inputs.items.filter { item in item.path != entry.path && inputs.selection.isChosen(item.path) }
    }

    func collectionView(_ collectionView: UICollectionView, itemsForBeginning session: any UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        entry(at: indexPath).map(draggedItems(from:)) ?? []
    }

    /// What a drag that starts on `entry` carries.
    func draggedItems(from entry: VaultEntry) -> [UIDragItem] {
        guard let entries = inputs?.entries else { return [] }
        let dragged = draggedEntries(from: entry)
        inputs?.library.draggedRawPaths = Set(dragged.map(\.path.rawValue))
        return dragged.map { draggedEntry in
            let provider = NSItemProvider()
            let draggedItem = entries.draggedItem(forRawPath: draggedEntry.path.rawValue)
            provider.register(draggedItem)
            let item = UIDragItem(itemProvider: provider)
            if draggedEntry.path != entry.path { item.previewProvider = { [weak self] in self?.dragPreview(of: draggedEntry.path) } }
            return item
        }
    }

    /// The picture of another chosen tile that travels with the one under the finger; the system's own when it is off screen.
    private func dragPreview(of path: VaultPath) -> UIDragPreview? {
        guard let cell = collectionView?.visibleCells.lazy.compactMap({ cell in cell as? LibraryGridCell }).first(where: { cell in cell.entry?.path == path }),
              let snapshot = cell.contentView.snapshotView(afterScreenUpdates: false) else { return nil }
        return UIDragPreview(view: snapshot, parameters: Self.previewParameters(for: cell))
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionDidEnd session: any UIDragSession) {
        inputs?.library.draggedRawPaths = []
    }

    func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
        cell(at: indexPath).map(Self.previewParameters(for:))
    }

    /// The tile's rounded card, lifted without a ground of its own.
    static func previewParameters(for cell: LibraryGridCell) -> UIDragPreviewParameters {
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: cell.contentView.bounds, cornerRadius: LibraryGridCell.cornerRadius)
        return parameters
    }
}

// MARK: Dropping

/// Drops on the grid: over a folder's tile the folder is marked and takes what is dropped, anywhere else the folder shown
/// does. Vault items move and files from other apps are copied, as the library's drop action decides.
@MainActor
final class LibraryGridDropping: NSObject, UIDropInteractionDelegate {
    private weak var grid: LibraryGridController?
    /// The folder tile the drag is over.
    private(set) var targetedFolder: VaultPath?
    /// The rest before the targeted folder opens.
    private var springLoading: Task<Void, Never>?
    /// Times that rest; a test gives one it steps.
    var clock: any ApplicationClock = LiveApplicationClock()

    init(grid: LibraryGridController) {
        self.grid = grid
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: LibraryDropReader.acceptedTypes.map(\.identifier))
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        if let collectionView = grid?.collectionView { moveTarget(to: session.location(in: collectionView)) }
        return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { endTargeting() }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { endTargeting() }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let collectionView = grid?.collectionView else { return }
        receive(session.items.map(\.itemProvider), at: session.location(in: collectionView))
    }

    /// Marks the folder under a drag at a place of the grid, or the grid itself where there is none.
    func moveTarget(to location: CGPoint) {
        let folder = folder(at: location)
        mark(folder)
        grid?.inputs?.actions.setDropTargeted(folder == nil)
    }

    /// Hands what is dropped at a place of the grid to the folder there, or to the folder shown.
    func receive(_ providers: [NSItemProvider], at location: CGPoint) {
        guard let inputs = grid?.inputs else { return }
        let folder = folder(at: location) ?? inputs.library.folder
        endTargeting()
        _ = inputs.actions.drops.receive(providers, folder) // What cannot be used is left where it was.
    }

    func endTargeting() {
        mark(nil)
        grid?.inputs?.actions.setDropTargeted(false)
    }

    private func folder(at location: CGPoint) -> VaultPath? {
        guard let grid, let indexPath = grid.collectionView?.indexPathForItem(at: location), let entry = grid.entry(at: indexPath) else { return nil }
        return entry.isDirectory ? entry.path : nil
    }

    private func mark(_ folder: VaultPath?) {
        guard folder != targetedFolder else { return }
        targetedFolder = folder
        openAfterRest(folder)
        for case let cell as LibraryGridCell in grid?.collectionView?.visibleCells ?? [] { cell.isDropTargeted = folder != nil && cell.entry?.path == folder }
    }

    /// Opens a folder a drag rests on, as Files does, so the folders inside it can be reached.
    private func openAfterRest(_ folder: VaultPath?) {
        springLoading?.cancel()
        springLoading = nil
        guard let folder, let inputs = grid?.inputs, LibraryFolderSpringLoading.opens(folder, draggedRawPaths: inputs.library.draggedRawPaths) else { return }
        springLoading = Task { [weak self, clock] in
            do { try await clock.sleep(for: FolderSpringLoading.delay) } catch { return } // The drag moved on.
            guard let self, self.targetedFolder == folder, let inputs = self.grid?.inputs,
                  let entry = inputs.items.first(where: { entry in entry.path == folder }) else { return }
            self.mark(nil)
            inputs.actions.open(entry)
        }
    }

    /// A tile scrolled on screen under a drag shows the mark if it is the folder's.
    func markTarget(in cell: LibraryGridCell, at indexPath: IndexPath) {
        cell.isDropTargeted = targetedFolder != nil && grid?.entry(at: indexPath)?.path == targetedFolder
    }
}
#endif
