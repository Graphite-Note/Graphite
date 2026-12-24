/**
 * File: FileTreeDragHostedTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What a drag of a row of the iPad's file list carries, asked of the list in Graphite's window as UIKit asks
 *              when a finger lifts the row: the vault item for Graphite's own drops, and for a file its name and the new
 *              window it opens at the screen's edge; the rows of a filtered list too, and a row being renamed nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
@testable import GraphiteUI

/// The drag is part of the row itself (`VaultEntryRow.draggedOutOfTheList`), and the list lifts the row all the same.
@MainActor
final class FileTreeDragHostedTests: SettingsHostedTestCase {
    /// What the drag of one row carries.
    private struct DraggedRow: Equatable {
        let path: String
        let suggestedName: String?
        /// The file the new window shows that iPadOS opens at the screen's edge.
        let windowFilePath: String?
    }

    private func openWorkspace() async throws -> WorkspaceModel {
        let files = ["Courses/Week 1.md": "Week one.\n", "Courses/Week 2.md": "Week two.\n", "Root.md": "Root.\n"]
        let vault = try TemporaryVault.make(prefix: "FileTreeDragHosted", files: files, for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed") { workspace.hasCompletedIndexScan }
        workspace.expandedFolders = [try VaultPath("Courses")]
        return workspace
    }

    private func collectionViews(in view: UIView) -> [UICollectionView] {
        (view as? UICollectionView).map { list in [list] } ?? view.subviews.flatMap(collectionViews)
    }

    /// The vault items the lists on screen give a drag of each of their rows, as UIKit asks when a finger lifts a row.
    private func dragItems(in controller: UIViewController) -> [UIDragItem] {
        let session = RowDragSession()
        return collectionViews(in: controller.view).filter { list in list.window != nil }.flatMap { list in
            list.indexPathsForVisibleItems.sorted().flatMap { indexPath in
                list.dragDelegate?.collectionView(list, itemsForBeginning: session, at: indexPath) ?? []
            }
        }
        .filter { item in item.itemProvider.hasItemConformingToTypeIdentifier(UTType.graphiteVaultItem.identifier) }
    }

    private func draggedRows(in controller: UIViewController) async throws -> [DraggedRow] {
        var rows: [DraggedRow] = []
        for provider in dragItems(in: controller).map(\.itemProvider) {
            let encoded: Data = try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.graphiteVaultItem.identifier) { data, error in
                    continuation.resume(with: data.map(Result.success) ?? .failure(error ?? CocoaError(.fileReadUnknown)))
                }
            }
            var windowFilePath: String?
            if provider.canLoadObject(ofClass: NSUserActivity.self) {
                windowFilePath = try await withCheckedThrowingContinuation { continuation in
                    _ = provider.loadObject(ofClass: NSUserActivity.self) { activity, error in
                        if let error { return continuation.resume(throwing: error) }
                        let content = (activity as? NSUserActivity).flatMap(GraphiteWindowContent.init(activity:))
                        continuation.resume(returning: content?.filePath)
                    }
                }
            }
            let item = try JSONDecoder().decode(VaultItemTransfer.self, from: encoded)
            rows.append(DraggedRow(path: item.path, suggestedName: provider.suggestedName, windowFilePath: windowFilePath))
        }
        return rows
    }

    func testARowsDragCarriesItsFileInTheTreeInAFilteredListAndNotWhileItIsRenamed() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's window; a phone has no second one.
        let workspace = try await openWorkspace()
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1180, height: 820), horizontalSizeClass: .regular)
        try await showSidebar(in: controller)
        let folder = DraggedRow(path: "Courses", suggestedName: nil, windowFilePath: nil)
        let firstWeek = DraggedRow(path: "Courses/Week 1.md", suggestedName: "Week 1.md", windowFilePath: "Courses/Week 1.md")
        let secondWeek = DraggedRow(path: "Courses/Week 2.md", suggestedName: "Week 2.md", windowFilePath: "Courses/Week 2.md")
        let root = DraggedRow(path: "Root.md", suggestedName: "Root.md", windowFilePath: "Root.md")
        try await waitUntil("a drag of every row of the tree") { self.dragItems(in: controller).count == 4 }
        let treeRows = try await draggedRows(in: controller)
        XCTAssertEqual(treeRows, [folder, firstWeek, secondWeek, root])

        workspace.fileTreeContents.filter.text = "week 2"
        try await waitUntil("a drag of the two rows the filter keeps") { self.dragItems(in: controller).count == 2 }
        let filteredRows = try await draggedRows(in: controller)
        XCTAssertEqual(filteredRows, [folder, secondWeek])
        workspace.fileTreeContents.filter.text = ""
        try await waitUntil("the whole tree again") { self.dragItems(in: controller).count == 4 }

        // Asked while the sidebar still slides in, the name is typed in a sheet instead.
        try await waitUntil("the tree takes a name in its rows") { workspace.fileTreeNaming?.canNameInRows == true }
        workspace.requestRename(try VaultPath("Root.md"))
        XCTAssertNil(workspace.fileSheet, "The row takes the name, not a sheet.")
        try await waitUntil("the name field takes the row's place, with nothing to drag") { self.dragItems(in: controller).count == 3 }
        let rowsBesideTheField = try await draggedRows(in: controller)
        XCTAssertEqual(rowsBesideTheField, [folder, firstWeek, secondWeek])
    }
}

/// A finger's lift of a row as UIKit's drag session describes it to the list. UIKit makes its own sessions only from a
/// hand's drag, so a test gives this one in its place.
@MainActor
private final class RowDragSession: NSObject, UIDragSession {
    var localContext: Any?
    let items: [UIDragItem] = []

    func location(in view: UIView) -> CGPoint { .zero }
    var allowsMoveOperation: Bool { true }
    var isRestrictedToDraggingApplication: Bool { false }
    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool { false }
    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool { false }
}
#endif
