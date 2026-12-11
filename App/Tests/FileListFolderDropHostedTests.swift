/**
 * File: FileListFolderDropHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The file list's folder drop on iOS: the interaction stands in front of the list's own drop delegate once,
 *              stands there again when the list's delegate is set anew, and finds the folder of the row under the drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */
#if os(iOS)
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// Asked for 2026-12-11: "moving files around to other folders in the vault is not easy nor is smooth". A real drag in the
/// simulator found that no folder of the list ever took a drop: SwiftUI's list sends drops to its own delegate only.
@MainActor
final class FileListFolderDropHostedTests: XCTestCase {
    /// SwiftUI's delegate as the list has it; it takes nothing here.
    private final class ListOwnDropDelegate: NSObject, UICollectionViewDropDelegate {
        func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {}
    }

    /// A list of two rows, the first a folder's row (with its marker) and the second a file's.
    private final class TwoRowList: NSObject, UICollectionViewDataSource {
        let list: UICollectionView
        let folder: VaultPath

        init(folder: VaultPath) {
            self.folder = folder
            let layout = UICollectionViewFlowLayout()
            layout.itemSize = CGSize(width: 300, height: 44)
            layout.minimumLineSpacing = 0
            list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 300, height: 400), collectionViewLayout: layout)
            super.init()
            list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "row")
            list.dataSource = self
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 2 }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath)
            cell.contentView.subviews.forEach { subview in subview.removeFromSuperview() }
            let content = UIView(frame: cell.contentView.bounds)
            cell.contentView.addSubview(content)
            if indexPath.item == 0 {
                // A marker of the row the cell showed before, out of sight, comes first in the cell.
                let earlierRowsMarker = FileListFolderDropMarker(frame: content.bounds)
                earlierRowsMarker.target = FileListFolderDropTarget(folder: .root, receive: { _, _ in true }, setTargeted: { _ in })
                earlierRowsMarker.isHidden = true
                content.addSubview(earlierRowsMarker)
                let marker = FileListFolderDropMarker(frame: content.bounds)
                marker.target = FileListFolderDropTarget(folder: folder, receive: { _, _ in true }, setTargeted: { _ in })
                content.addSubview(marker)
            }
            return cell
        }
    }

    func testTheInteractionStandsInFrontOfTheListsDelegateOnceAndAgainWhenItIsSetAnew() throws {
        let rows = TwoRowList(folder: try VaultPath("Projects"))
        let ownDelegate = ListOwnDropDelegate()
        rows.list.dropDelegate = ownDelegate

        FileListFolderDropInteraction.install(on: rows.list)
        let interaction = try XCTUnwrap(rows.list.dropDelegate as? FileListFolderDropInteraction, "The folder drop answers the list's drops")
        XCTAssertTrue(rows.list.interactions.contains { $0 === interaction }, "The list keeps it")

        FileListFolderDropInteraction.install(on: rows.list)
        XCTAssertEqual(rows.list.interactions.filter { $0 is FileListFolderDropInteraction }.count, 1, "Every folder row installs it; the list has one")

        rows.list.dropDelegate = ownDelegate // as SwiftUI may when it updates the list
        FileListFolderDropInteraction.install(on: rows.list)
        XCTAssertTrue(rows.list.dropDelegate === interaction, "The next row put in a window puts it back in front")
        XCTAssertEqual(rows.list.interactions.filter { $0 is FileListFolderDropInteraction }.count, 1)
    }

    func testTheFolderUnderTheDragIsTheFolderOfItsRowAndAFilesRowHasNone() throws {
        let rows = TwoRowList(folder: try VaultPath("Projects/Garden"))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        window.addSubview(rows.list)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        rows.list.layoutIfNeeded()

        let interaction = FileListFolderDropInteraction()
        XCTAssertEqual(interaction.folderMarker(under: CGPoint(x: 150, y: 22), in: rows.list)?.target?.folder, try VaultPath("Projects/Garden"),
                       "The row's own folder, not the hidden marker of the row its cell showed before")
        XCTAssertNil(interaction.folderMarker(under: CGPoint(x: 150, y: 66), in: rows.list), "A file's row takes no drop into a folder")
        XCTAssertNil(interaction.folderMarker(under: CGPoint(x: 150, y: 300), in: rows.list), "Nor does the list below its rows")
    }
}
#endif
