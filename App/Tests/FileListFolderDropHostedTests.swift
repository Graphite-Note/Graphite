/**
 * File: FileListFolderDropHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The file list's folder drop on iOS: the interaction stands in front of the list's own drop delegate once,
 *              stands there again when the list's delegate is set anew, and finds the folder of the row under the drag.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 01/01/2027
 */
#if os(iOS)
import XCTest
import SwiftUI
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// Asked for 2026-12-11: "moving files around to other folders in the vault is not easy nor is smooth". A real drag in the
/// simulator found that no folder of the list ever took a drop: SwiftUI's list sends drops to its own delegate only.
@MainActor
final class FileListFolderDropHostedTests: SettingsHostedTestCase {
    /// SwiftUI's delegate as the list has it; it takes nothing here.
    private final class ListOwnDropDelegate: NSObject, UICollectionViewDropDelegate {
        func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {}
    }

    /// A list of two rows, the first with its folder's marker and the second without one.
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

    func testTheFolderUnderTheDragIsTheFolderOfItsRowAndARowWithoutAMarkerHasNone() throws {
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
        XCTAssertNil(interaction.folderMarker(under: CGPoint(x: 150, y: 66), in: rows.list), "A row without a marker names no folder")
        XCTAssertNil(interaction.folderMarker(under: CGPoint(x: 150, y: 300), in: rows.list), "Nor does the list below its rows")
    }

    /// A drop on a file inside a folder never reached that folder: only the folders' rows told the list which folder they were.
    func testADropOnAFilesRowLandsInItsFolderWhichIsMarkedMeanwhile() async throws {
        let workspace = device.makeWorkspace()
        let files = ["Garden/Plan.md": "beds", "Garden/Seeds.md": "peas", "Zoo.md": "animals"]
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "FileRowDrop", files: files, for: self).root)
        workspace.expandedFolders = [try VaultPath("Garden")]
        _ = try host(SidebarAlone(workspace: workspace))
        let window = try XCTUnwrap(window)
        func markers(in view: UIView) -> [FileListFolderDropMarker] {
            ((view as? FileListFolderDropMarker).map { marker in [marker] } ?? []) + view.subviews.flatMap { subview in markers(in: subview) }
        }
        // Listed here rather than by the folder's row, which in some runs never listed it: the drop is what is tested.
        let isListed = await workspace.listFoldersInFileTree(above: try VaultPath("Garden/Plan.md"))
        XCTAssertTrue(isListed)
        try await waitUntil("the folder's row and the three files' rows are in the list", timeoutSeconds: 20) { markers(in: window).count >= 4 }
        let list = try XCTUnwrap(scrollViews(in: window).compactMap { scrollView in scrollView as? UICollectionView }.first { list in !markers(in: list).isEmpty })
        let interaction = try XCTUnwrap(list.dropDelegate as? FileListFolderDropInteraction)

        // What the list finds under a drag held over each row, from the top.
        func rowTargets() -> [FileListFolderDropTarget] {
            let rows = markers(in: list).map { marker in marker.convert(CGPoint(x: marker.bounds.midX, y: marker.bounds.midY), to: list) }.sorted { left, right in left.y < right.y }
            return rows.compactMap { place in interaction.folderMarker(under: place, in: list)?.target }
        }
        // A drag finds no row that is still clear, as the folder's files are for a moment after it opens.
        try await waitUntil("the four rows are shown", timeoutSeconds: 20) { rowTargets().count == 4 }
        let targets = rowTargets()
        XCTAssertEqual(targets.map(\.folder.rawValue), ["Garden", "Garden", "Garden", ""], "The folder, its two files, and the file in no folder.")
        guard targets.count == 4 else { return }

        let contents = workspace.fileTreeContents
        targets[1].setTargeted(true)
        XCTAssertEqual(contents.dropTargetFolder?.rawValue, "Garden", "The folder is marked while the drag is over its file.")
        targets[2].setTargeted(true)
        targets[1].setTargeted(false)
        XCTAssertEqual(contents.dropTargetFolder?.rawValue, "Garden", "The next row was told first; the row left does not end its mark.")
        targets[2].setTargeted(false)
        XCTAssertNil(contents.dropTargetFolder)
        targets[3].setTargeted(true)
        XCTAssertEqual(contents.dropTargetFolder, .root)
        targets[3].setTargeted(false)
    }

    /// A row that leaves and comes back before the list is done with it is handed what it remembered. However short the
    /// time between, it must not stay clear.
    func testARowThatLeavesAndComesBackAtOnceIsShownInTheEnd() async throws {
        let workspace = device.makeWorkspace()
        let files = ["Garden/Plan.md": "beds", "Garden/Seeds.md": "peas", "Garden/Soil.md": "loam", "Zoo.md": "animals"]
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "FileRowReturn", files: files, for: self).root)
        let garden = try VaultPath("Garden")
        workspace.expandedFolders = [garden]
        _ = try host(SidebarAlone(workspace: workspace))
        let window = try XCTUnwrap(window)
        let isListed = await workspace.listFoldersInFileTree(above: try VaultPath("Garden/Plan.md"))
        XCTAssertTrue(isListed)
        func markers(in view: UIView) -> [FileListFolderDropMarker] {
            ((view as? FileListFolderDropMarker).map { marker in [marker] } ?? []) + view.subviews.flatMap { subview in markers(in: subview) }
        }
        func fullyShownRows() -> Int {
            markers(in: window).filter { marker in
                var view: UIView? = marker
                while let shownView = view, !(shownView is UICollectionView) {
                    if shownView.isHidden || shownView.alpha < 0.99 { return false }
                    view = shownView.superview
                }
                return marker.window != nil
            }.count
        }
        let clock = LiveApplicationClock()
        func wait(_ seconds: Double) async throws { try await clock.sleep(for: .seconds(seconds)) }
        try await waitUntil("the five rows are shown", timeoutSeconds: 20) { fullyShownRows() == 5 }

        let contents = workspace.fileTreeContents
        let rootEntries = workspace.listings.rootEntries
        let withoutZoo = rootEntries.filter { entry in entry.path.rawValue != "Zoo.md" }
        var sawAClearRow = false
        for gap in [0.01, 0.03, 0.06, 0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.5, 0.6] {
            // A folder closed and opened again.
            workspace.expandedFolders = []
            try await wait(gap)
            workspace.expandedFolders = [garden]
            try await wait(0.02)
            sawAClearRow = sawAClearRow || fullyShownRows() < 5
            try await wait(1)
            XCTAssertEqual(fullyShownRows(), 5, "A folder opened again \(gap) s after closing")
            // A file deleted and put back.
            contents.apply(rootEntries: withoutZoo, expandedFolders: [garden])
            try await wait(gap)
            contents.apply(rootEntries: rootEntries, expandedFolders: [garden])
            try await wait(1)
            XCTAssertEqual(fullyShownRows(), 5, "A file put back \(gap) s after it was deleted")
            // Back and forth with no rest between.
            for _ in 0..<3 {
                workspace.expandedFolders = []
                try await wait(gap)
                workspace.expandedFolders = [garden]
                try await wait(gap)
            }
            try await wait(1)
            XCTAssertEqual(fullyShownRows(), 5, "A folder closed and opened three times, \(gap) s apart")
        }
        XCTAssertTrue(sawAClearRow, "The check can tell a clear row from a shown one")

        let zoo = try VaultPath("Zoo.md")
        contents.apply(rootEntries: withoutZoo, expandedFolders: [garden])
        try await wait(1)
        contents.apply(rootEntries: rootEntries, expandedFolders: [garden])
        try await waitUntil("the file put back waits for its room") { contents.arrivalDelay(of: zoo) != nil }
        // Listed again with nothing new, as a folder read a second time is.
        contents.apply(rootEntries: rootEntries, expandedFolders: [garden])
        try await wait(1)
        XCTAssertNil(contents.arrivalDelay(of: zoo), "The wait is forgotten once the row has arrived")
    }
}
#endif
