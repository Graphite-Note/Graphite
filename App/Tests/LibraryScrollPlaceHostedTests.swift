/**
 * File: LibraryScrollPlaceHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The library's grid on the iPad and the iPhone comes back where it was scrolled to, after a file that took
 *              its place, in a window of another width, and on the way back up from a folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LibraryScrollPlaceHostedTests: SettingsHostedTestCase {
    /// What the window's first side shows: the library, or a file in its place.
    @MainActor @Observable
    final class FirstSide {
        var isLibraryShown = true
        var width: CGFloat
        init(width: CGFloat) { self.width = width }
    }

    private struct FirstSideView: View {
        let side: FirstSide
        let library: LibraryModel
        let workspace: WorkspaceModel

        var body: some View {
            VStack(spacing: 0) {
                if side.isLibraryShown {
                    LibraryView(library: library, vault: workspace.libraryVault,
                                actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                                entries: workspace.libraryEntryPresentation { _, _ in })
                } else {
                    Text("A file")
                }
            }
            .frame(width: side.width)
        }
    }

    private let library = LibraryModel()

    /// Eighty folders and a hundred and twenty notes, some with names of two lines, whose rows are higher than estimated.
    private func showLibrary() async throws -> FirstSide {
        let vault = try TemporaryVault.make(prefix: "LibraryScrollPlace", for: self).root
        for folderNumber in 1...80 {
            let folder = vault.appendingPathComponent(String(format: "Folder %02d", folderNumber))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard folderNumber == 60 else { continue }
            for noteNumber in 1...90 { try Data("Text".utf8).write(to: folder.appendingPathComponent(String(format: "Week %02d.md", noteNumber))) }
        }
        for noteNumber in 1...120 {
            let name = String(format: noteNumber.isMultiple(of: 7) ? "Note %03d with a name long enough for two lines" : "Note %03d", noteNumber)
            try Data("Text".utf8).write(to: vault.appendingPathComponent(name + ".md"))
        }
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .library
        try await workspace.openFolderAsVault(vault)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let side = FirstSide(width: scene.effectiveGeometry.coordinateSpace.bounds.width)
        _ = try host(FirstSideView(side: side, library: library, workspace: workspace))
        return side
    }

    /// The grid in the window, once it is laid out.
    private func grid(otherThan gridLeft: UICollectionView? = nil) async throws -> LibraryGridCollectionView {
        var grid: LibraryGridCollectionView?
        try await waitUntil("the library's grid is laid out", timeoutSeconds: 30) {
            self.window?.layoutIfNeeded()
            grid = self.grids(in: self.window).first { shownGrid in shownGrid !== gridLeft && shownGrid.window != nil && !shownGrid.visibleCells.isEmpty }
            return grid != nil
        }
        return try XCTUnwrap(grid)
    }

    private func grids(in view: UIView?) -> [LibraryGridCollectionView] {
        guard let view else { return [] }
        return (view as? LibraryGridCollectionView).map { grid in [grid] } ?? view.subviews.flatMap(grids)
    }

    /// The first tile on screen, and how far it is from the grid's top.
    private func topTile(of grid: UICollectionView) throws -> (path: VaultPath, distance: CGFloat) {
        let shownTop = grid.bounds.minY + grid.adjustedContentInset.top
        let cells = grid.visibleCells.compactMap { cell in cell as? LibraryGridCell }.filter { cell in cell.frame.maxY > shownTop && cell.entry != nil }
        let first = try XCTUnwrap(cells.min { cell, otherCell in (cell.frame.minY, cell.frame.minX) < (otherCell.frame.minY, otherCell.frame.minX) })
        return (try XCTUnwrap(first.entry?.path), first.frame.minY - shownTop)
    }

    private func scroll(_ grid: UICollectionView, toShare share: CGFloat) {
        grid.contentOffset.y = (grid.contentSize.height - grid.bounds.height) * share
        grid.layoutIfNeeded()
    }

    func testTheLibraryComesBackWhereItWasAfterAFile() async throws {
        let side = try await showLibrary()
        for share in [0.6, 1, 0.3] as [CGFloat] {
            let gridLeft = try await grid()
            scroll(gridLeft, toShare: share)
            let place = try topTile(of: gridLeft)
            XCTAssertGreaterThan(gridLeft.contentOffset.y, 100)
            side.isLibraryShown = false
            try await waitUntil("the file is shown") { self.window?.layoutIfNeeded(); return self.grids(in: self.window).isEmpty }
            side.isLibraryShown = true
            let shownPlace = try topTile(of: try await grid())
            XCTAssertEqual(shownPlace.path, place.path)
            XCTAssertEqual(shownPlace.distance, place.distance, accuracy: 1)
        }
    }

    func testTheSameTileIsAtTheTopInANarrowerWindow() async throws {
        let side = try await showLibrary()
        let gridLeft = try await grid()
        scroll(gridLeft, toShare: 0.5)
        let place = try topTile(of: gridLeft)
        side.isLibraryShown = false
        try await waitUntil("the file is shown") { self.window?.layoutIfNeeded(); return self.grids(in: self.window).isEmpty }
        side.width *= 0.6
        side.isLibraryShown = true
        let narrowGrid = try await grid()
        XCTAssertTrue(narrowGrid.visibleCells.contains { cell in (cell as? LibraryGridCell)?.entry?.path == place.path })
        XCTAssertEqual(try topTile(of: narrowGrid).distance, place.distance, accuracy: 1)
    }

    func testAFolderAroundComesBackAndAFolderOpenedStartsAtItsTop() async throws {
        _ = try await showLibrary()
        let folder = try VaultPath("Folder 60")
        let rootGrid = try await grid()
        scroll(rootGrid, toShare: 0.4)
        let place = try topTile(of: rootGrid)
        await library.show(folder)
        let folderGrid = try await grid(otherThan: rootGrid)
        XCTAssertLessThanOrEqual(folderGrid.contentOffset.y, -folderGrid.adjustedContentInset.top + 1)
        scroll(folderGrid, toShare: 0.5)

        await library.show(.root)
        let rootGridAgain = try await grid(otherThan: folderGrid)
        XCTAssertEqual(try topTile(of: rootGridAgain).path, place.path)

        await library.show(folder)
        let folderGridAgain = try await grid(otherThan: rootGridAgain)
        XCTAssertLessThanOrEqual(folderGridAgain.contentOffset.y, -folderGridAgain.adjustedContentInset.top + 1, "Opened again, it starts at its top.")
        await library.showHome()
        let homeGrid = try await grid(otherThan: folderGridAgain)
        XCTAssertLessThanOrEqual(homeGrid.contentOffset.y, -homeGrid.adjustedContentInset.top + 1, "Home is the top of the vault.")
    }
}
#endif
