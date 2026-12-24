/**
 * File: LibraryGridMenus.swift
 * ----------------------------
 * Layer: UI
 * Description: The menu a touch and hold on a tile of the library's grid opens on the iPad and the iPhone: the file tree's
 *              own entries, Customize Folder… for a folder, and on the iPad a file's first page above them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

extension LibraryGridController {
    /// While several tiles are chosen the bar over the grid holds the actions and the tiles have no menu.
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                        point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let entry = entry(at: indexPath), inputs?.selection.isSelecting == false else { return nil }
        return UIContextMenuConfiguration(identifier: entry.path.rawValue as NSString, previewProvider: previewProvider(for: entry)) { [weak self] _ in
            self?.menu(of: entry)
        }
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        highlightPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? {
        targetedPreview(at: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        dismissalPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? {
        targetedPreview(at: indexPath)
    }

    private func targetedPreview(at indexPath: IndexPath) -> UITargetedPreview? {
        cell(at: indexPath).map { cell in UITargetedPreview(view: cell.contentView, parameters: Self.previewParameters(for: cell)) }
    }

    /// A tile is small on an iPad's screen, and the menu has room for the page above it.
    private func previewProvider(for entry: VaultEntry) -> UIContextMenuContentPreviewProvider? {
        guard !entry.isDirectory, SettingsDevice.current == .pad, let inputs else { return nil }
        return {
            let preview = LibraryTileMenuPreview(entry: entry, displayName: inputs.entries.displayName(entry.path), library: inputs.library)
                .environment(\.vaultSide, inputs.vaultSide)
            let controller = UIHostingController(rootView: preview)
            controller.preferredContentSize = controller.sizeThatFits(in: UIView.layoutFittingExpandedSize)
            return controller
        }
    }

    // MARK: The menu

    /// The entries of `VaultEntryMenu`, which the file tree shows, as a UIKit menu.
    func menu(of entry: VaultEntry) -> UIMenu? {
        guard let inputs else { return nil }
        let sections = inputs.entries.menu(entry).sections(in: inputs.menuSurroundings).map { section in
            section.items.map(action(for:))
        }
        return UIMenu(children: ([customizeActions(of: entry)] + sections).filter { actions in !actions.isEmpty }.map { actions in
            UIMenu(options: .displayInline, children: actions)
        })
    }

    private func customizeActions(of entry: VaultEntry) -> [UIAction] {
        guard entry.isDirectory else { return [] }
        return [UIAction(title: "Customize Folder…", image: UIImage(systemName: "paintpalette")) { [weak self] _ in
            guard let self, let cell = shownCell(of: entry) else { return }
            customizeFolder(entry, over: cell)
        }]
    }

    private func action(for item: VaultEntryMenuItem) -> UIAction {
        var attributes: UIMenuElement.Attributes = []
        if item.isDestructive { attributes.insert(.destructive) }
        if !item.isEnabled { attributes.insert(.disabled) }
        return UIAction(title: item.title, image: UIImage(systemName: item.systemImage), attributes: attributes) { _ in item.perform() }
    }

    private func shownCell(of entry: VaultEntry) -> LibraryGridCell? {
        collectionView?.visibleCells.lazy.compactMap { cell in cell as? LibraryGridCell }.first { cell in cell.entry?.path == entry.path }
    }
}
#endif
