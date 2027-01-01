/**
 * File: MacLibraryGridDragAndDrop.swift
 * -------------------------------------
 * Layer: UI
 * Description: Drags out of the library's grid on the Mac, and drops on it: on a folder's tile, or on the folder shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

extension VaultItemTransfer {
    /// What a drag of the item puts on the pasteboard: the item for Graphite's own drops, which read it first, and its file for
    /// the Finder, Mail and other apps.
    func pasteboardItem() -> NSPasteboardItem? {
        guard let data = try? JSONEncoder().encode(self) else { return nil } // Two strings and an address, which always encode.
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(data, forType: MacPastedAttachment.vaultItemType)
        if let fileLocation { pasteboardItem.setString(fileLocation.absoluteString, forType: .fileURL) }
        return pasteboardItem
    }
}

// MARK: Dragging out

extension MacLibraryGridView: NSDraggingSource {
    /// A drag that starts on a chosen tile carries every chosen tile, the one under the pointer first.
    func draggedEntries(from entry: VaultEntry) -> [VaultEntry] {
        guard let inputs, inputs.selection.isChosen(entry.path) else { return [entry] }
        return [entry] + inputs.items.filter { item in item.path != entry.path && inputs.selection.isChosen(item.path) }
    }

    func beginDragging(_ entry: VaultEntry, with event: NSEvent) {
        let items = draggingItems(from: entry)
        guard !items.isEmpty else { return }
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .default
    }

    /// The items of a drag from `entry`'s tile, each with its tile's picture, or the pressed tile's place where its own is off
    /// screen.
    func draggingItems(from entry: VaultEntry) -> [NSDraggingItem] {
        guard let inputs else { return [] }
        let dragged = draggedEntries(from: entry)
        inputs.library.draggedRawPaths = Set(dragged.map(\.path.rawValue))
        // The drag gives other apps the files themselves, so their last edits are saved while it is on its way.
        Task { for draggedEntry in dragged { await inputs.entries.saveEdits(draggedEntry.path) } }
        let pressedFrame = tiles[entry.path]?.frame ?? .zero
        return dragged.compactMap { draggedEntry in
            guard let pasteboardItem = inputs.entries.draggedItem(forRawPath: draggedEntry.path.rawValue).pasteboardItem() else { return nil }
            let item = NSDraggingItem(pasteboardWriter: pasteboardItem)
            let tile = tiles[draggedEntry.path]
            item.setDraggingFrame(tile?.frame ?? pressedFrame, contents: tile?.dragPicture)
            return item
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move, .generic, .link] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        inputs?.library.draggedRawPaths = []
    }
}

private extension MacLibraryTile {
    /// The tile as it is drawn, for a drag.
    var dragPicture: NSImage? {
        guard let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: bitmap)
        let picture = NSImage(size: bounds.size)
        picture.addRepresentation(bitmap)
        return picture
    }
}

// MARK: Dropping

/// Drops on the grid: over a folder's tile the folder is marked and takes what is dropped, anywhere else the folder shown
/// does. Vault items move and files from other apps are copied, as the library's drop action decides.
@MainActor
final class MacLibraryGridDropping: DropDelegate {
    weak var grid: MacLibraryGridView?
    /// The folder tile the drag is over.
    private(set) var targetedFolder: VaultPath?
    /// The rest before the targeted folder opens.
    private var springLoading: Task<Void, Never>?
    /// Times that rest; a test gives one it steps.
    var clock: any ApplicationClock = LiveApplicationClock()

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: LibraryDropReader.acceptedTypes) }

    func dropEntered(info: DropInfo) { moveTarget(to: info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        moveTarget(to: info.location)
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { endTargeting() }

    func performDrop(info: DropInfo) -> Bool { receive(info.itemProviders(for: LibraryDropReader.acceptedTypes), at: info.location) }

    /// Marks the folder under a drag at a place of the visible grid, or the grid itself where there is none.
    func moveTarget(to location: CGPoint) {
        let folder = folder(at: location)
        mark(folder)
        grid?.inputs?.actions.setDropTargeted(folder == nil)
    }

    /// Hands what is dropped at a place of the visible grid to the folder there, or to the folder shown.
    func receive(_ providers: [NSItemProvider], at location: CGPoint) -> Bool {
        guard let inputs = grid?.inputs else { return false }
        let folder = folder(at: location) ?? inputs.folder
        endTargeting()
        return inputs.actions.drops.receive(providers, folder)
    }

    func endTargeting() {
        mark(nil)
        grid?.inputs?.actions.setDropTargeted(false)
    }

    private func folder(at location: CGPoint) -> VaultPath? {
        guard let grid, let entry = grid.tile(at: grid.point(atShownPlace: location))?.entry else { return nil }
        return entry.isDirectory ? entry.path : nil
    }

    private func mark(_ folder: VaultPath?) {
        guard folder != targetedFolder else { return }
        if let targetedFolder { grid?.tiles[targetedFolder]?.isDropTargeted = false }
        targetedFolder = folder
        if let folder { grid?.tiles[folder]?.isDropTargeted = true }
        openAfterRest(folder)
    }

    /// Opens a folder a drag rests on, as the Finder does, so the folders inside it can be reached.
    private func openAfterRest(_ folder: VaultPath?) {
        springLoading?.cancel()
        springLoading = nil
        guard let folder, let inputs = grid?.inputs, LibraryFolderSpringLoading.opens(folder, draggedRawPaths: inputs.library.draggedRawPaths) else { return }
        springLoading = Task { [weak self, clock] in
            do { try await clock.sleep(for: FolderSpringLoading.delay) } catch { return } // The drag moved on.
            guard let self, targetedFolder == folder, let grid, let entry = grid.entry(of: folder) else { return }
            mark(nil)
            grid.inputs?.actions.open(entry)
        }
    }
}
#endif
