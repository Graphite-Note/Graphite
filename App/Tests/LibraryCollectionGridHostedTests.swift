/**
 * File: LibraryCollectionGridHostedTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: The library's grid on the iPad and the iPhone: a reused cell shows nothing of the tile before it, and
 *              tapping, choosing, menus, dragging, dropping, customizing, revealing and VoiceOver's words are the tile's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class LibraryCollectionGridHostedTests: SettingsHostedTestCase {
    private var gridHost: LibraryGridTestHost?

    override func tearDown() async throws {
        gridHost?.close()
        gridHost = nil
        try await super.tearDown()
    }

    /// Sixty folders and a hundred and eighty files, whose previews go by the name: pictures of a color of their own, notes,
    /// files in the cloud and files without a preview.
    private func showGrid(folderCount: Int = 60, fileCount: Int = 180, fileName: (Int) -> String = LibraryCollectionGridHostedTests.fileName) async throws -> LibraryGridTestHost {
        let vault = try TemporaryVault.make(prefix: "LibraryCollectionGrid", for: self).root
        for folderNumber in 0..<folderCount {
            let folder = vault.appendingPathComponent(String(format: "Folder %03d", folderNumber))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for fileNumber in 0..<fileCount {
            try Data("Text \(fileNumber)".utf8).write(to: vault.appendingPathComponent(fileName(fileNumber)))
        }
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await LibraryMixedFolder.styleRootFolders(count: folderCount, store: try XCTUnwrap(workspace.store))
        let host = try await LibraryGridTestHost(workspace: workspace, size: CGSize(width: 834, height: 1_000)) { path, _ in await Self.preview(of: path) }
        gridHost = host
        try await waitUntil("the folder is listed", timeoutSeconds: 30) { host.library.items.count == folderCount + fileCount }
        host.update()
        return host
    }

    /// Every fourth file is a picture, a note, in the cloud, or of a kind without a preview.
    private nonisolated static func fileName(_ fileNumber: Int) -> String {
        let name = String(format: fileNumber.isMultiple(of: 5) ? "Tile %03d with a name long enough for two lines" : "Tile %03d", fileNumber)
        return name + [".png", ".md", ".pdf", ".canvas"][fileNumber % 4]
    }

    private nonisolated static func preview(of path: VaultPath) async -> LibraryTilePreview {
        switch path.fileExtension {
        case "png": await MainActor.run { solidPicture() }.map(LibraryTilePreview.picture) ?? .kindIcon
        case "md": .note(NotePreviewSummary.summary(ofPrefix: LibraryMixedFolder.noteText(numbered: 1), isWholeFile: true), picture: nil)
        case "pdf": .notDownloaded
        default: .kindIcon
        }
    }

    private static func solidPicture() -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }.cgImage
    }

    private func waitForPreviews(in host: LibraryGridTestHost) async throws {
        try await waitUntil("the previews of the tiles shown are drawn", timeoutSeconds: 30) {
            let shownFiles = host.cells.compactMap(\.entry).filter { entry in !entry.isDirectory }
            return shownFiles.allSatisfy { entry in host.library.visiblePreviews[entry.path] != nil }
        }
        // UIKit draws a tile again in the update after its preview came.
        try await waitUntil("the tiles show their previews") {
            host.layOut()
            return host.cells.allSatisfy { cell in cell.entry?.isDirectory != false || cell.artworkView.shown != .blankPage }
        }
        for cell in host.cells {
            guard let entry = cell.entry, !entry.isDirectory, host.library.visiblePreviews[entry.path] == nil else { continue }
            XCTFail("No preview of \(entry.path.rawValue); the library was told of \(cell.displayedEntry?.path.rawValue ?? "no tile") at \(cell.frame)")
        }
        host.layOut()
    }

    // MARK: Reuse

    /// A cell given back holds nothing a person or VoiceOver could take for the next tile's.
    func testACellGivenBackShowsNothingOfItsTile() async throws {
        let host = try await showGrid()
        host.asked.isBookmarked = { path in path.rawValue == "Folder 001" }
        host.beginSelecting()
        host.choose(try VaultPath("Folder 001"))
        host.grid.dropping.moveTarget(to: try host.cell("Folder 001").center)
        let cell = try host.cell("Folder 001")
        XCTAssertEqual(cell.nameLabel.text, "Folder 001")
        XCTAssertEqual(cell.markView.alpha, 1)
        XCTAssertFalse(cell.dropTargetView.isHidden)
        XCTAssertNotNil(cell.artworkView.imageView.image)
        cell.isHighlighted = true

        cell.prepareForReuse()
        XCTAssertNil(cell.entry)
        XCTAssertNil(cell.nameLabel.text)
        XCTAssertNil(cell.subtitleLabel.text)
        XCTAssertEqual(cell.markView.alpha, 0, "The mark of a chosen tile.")
        XCTAssertEqual(cell.selectionMark.alpha, 0, "The checked circle.")
        XCTAssertTrue(cell.dropTargetView.isHidden, "The mark of a drag held over a folder.")
        XCTAssertNil(cell.artworkView.imageView.image)
        XCTAssertEqual(cell.artworkView.shown, .nothing)
        XCTAssertEqual(cell.contentView.alpha, 1, "A finger that was down on the tile before.")
        XCTAssertNil(cell.accessibilityLabel)
        XCTAssertNil(cell.accessibilityCustomActions)
    }

    /// Scrolled down and up in jumps, with tiles chosen, every cell shows its own file's name, date, picture, state and choice.
    func testEveryCellShowsItsOwnTileWhileTheGridIsScrolled() async throws {
        let host = try await showGrid()
        host.asked.isBookmarked = { path in path.rawValue.hasPrefix("Tile 01") }
        host.beginSelecting()
        for entry in host.library.items.enumerated().filter({ item in item.offset.isMultiple(of: 3) }).map(\.element) { host.choose(entry.path) }
        var pathsOfCells: [ObjectIdentifier: Set<VaultPath>] = [:]
        let height = host.collectionView.contentSize.height
        for share in [0, 0.2, 0.4, 0.45, 0.7, 1, 0.8, 0.5, 0.3, 0.05, 0] as [CGFloat] {
            host.scroll(to: height * share)
            // Before the previews arrive, no cell may show the picture of the tile it showed before.
            checkTheTilesShown(in: host)
            try await waitForPreviews(in: host)
            checkTheTilesShown(in: host)
            for cell in host.cells { pathsOfCells[ObjectIdentifier(cell), default: []].formUnion([cell.entry?.path].compactMap(\.self)) }
        }
        XCTAssertLessThan(pathsOfCells.count, 120, "Cells are reused for the \(host.library.items.count) tiles.")
        XCTAssertTrue(pathsOfCells.values.contains { paths in paths.count >= 3 }, "One cell showed several tiles.")
    }

    /// The collection view may keep a row just off the screen and show it again as it is: it takes what changed meanwhile.
    func testTilesJustOffScreenShowTheChoiceMadeMeanwhile() async throws {
        let host = try await showGrid()
        host.asked.isBookmarked = { path in path.rawValue.hasPrefix("Tile 01") }
        for offset in stride(from: CGFloat(0), through: 600, by: 40) { host.scroll(to: offset) }
        host.beginSelecting()
        host.choose(try VaultPath("Folder 001"))
        for offset in stride(from: CGFloat(600), through: 0, by: -40) {
            host.scroll(to: offset)
            checkTheTilesShown(in: host)
        }
        for offset in stride(from: CGFloat(0), through: 600, by: 40) { host.scroll(to: offset) }
        host.endSelecting()
        for offset in stride(from: CGFloat(600), through: 0, by: -40) {
            host.scroll(to: offset)
            checkTheTilesShown(in: host)
        }
    }

    /// A chosen tile's circle takes another accent color at once.
    func testAChosenTileTakesAnotherAccentColor() async throws {
        let host = try await showGrid()
        host.beginSelecting()
        host.choose(try VaultPath("Folder 001"))
        let blueCircle = try averageColor(of: XCTUnwrap(try host.cell("Folder 001").selectionMark.imageView.image))
        XCTAssertGreaterThan(blueCircle.blue, blueCircle.red)
        host.accentColor = .red
        host.update()
        let redCircle = try averageColor(of: XCTUnwrap(try host.cell("Folder 001").selectionMark.imageView.image))
        XCTAssertGreaterThan(redCircle.red, redCircle.blue)
    }

    private func averageColor(of image: UIImage) throws -> (red: UInt8, blue: UInt8) {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .high
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        UIGraphicsPopContext()
        let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (pixel[0], pixel[2])
    }

    private func checkTheTilesShown(in host: LibraryGridTestHost) {
        XCTAssertGreaterThan(host.cells.count, 10)
        for cell in host.cells {
            guard let indexPath = host.collectionView.indexPath(for: cell), let entry = cell.entry else { XCTFail("A cell without a tile."); continue }
            let name = entry.path.rawValue
            XCTAssertEqual(entry, host.library.items[indexPath.item])
            XCTAssertEqual(cell.nameLabel.text, host.workspace.preferences.displayName(for: entry.path))
            XCTAssertEqual(cell.subtitleLabel.text, LibraryTileWording.subtitle(of: entry, in: host.library, sortOrder: .alphabetical), name)
            XCTAssertEqual(cell.content?.isBookmarked, name.hasPrefix("Tile 01"), name)
            let isChosen = host.selection.isChosen(entry.path)
            XCTAssertEqual(cell.selectionMark.selection, !host.selection.isSelecting ? .notSelecting : isChosen ? .chosen : .unchosen, name)
            XCTAssertEqual(cell.selectionMark.alpha, host.selection.isSelecting ? 1 : 0, name)
            XCTAssertEqual(cell.markView.alpha, isChosen ? 1 : 0, name)
            XCTAssertTrue(cell.dropTargetView.isHidden, name)
            checkArtwork(of: cell, entry: entry, library: host.library)
        }
    }

    private func checkArtwork(of cell: LibraryGridCell, entry: VaultEntry, library: LibraryModel) {
        let artwork = cell.artworkView, name = entry.path.rawValue
        if entry.isDirectory { return XCTAssertEqual(artwork.shown, .folder, name) }
        switch library.visiblePreviews[entry.path] {
        case .picture(let picture): XCTAssertTrue(artwork.imageView.image?.cgImage === picture, name)
        case .note:
            XCTAssertNotNil(library.visibleNotePages[entry.path], "\(name): the page is drawn with the preview.")
            XCTAssertTrue(artwork.imageView.image?.cgImage === library.visibleNotePages[entry.path], name)
        case .notDownloaded: XCTAssertEqual(artwork.shown, .kindIcon(systemImage: "icloud.and.arrow.down", caption: "In iCloud"), name)
        case .kindIcon: XCTAssertEqual(artwork.shown, .kindIcon(systemImage: entry.kind.librarySymbol, caption: nil), name)
        case nil:
            XCTAssertEqual(artwork.shown, .blankPage, name)
            XCTAssertNil(artwork.imageView.image, name)
        }
    }

    /// The library makes previews for the tiles on screen, and lets go of all of them with the grid.
    func testTheLibraryKnowsWhichTilesAreOnScreen() async throws {
        let host = try await showGrid()
        for offset in stride(from: CGFloat(0), through: 9_000, by: 700) {
            host.scroll(to: offset)
            try await waitForPreviews(in: host)
        }
        host.scroll(to: 2_400)
        try await waitForPreviews(in: host)
        let shownFiles = Set(host.cells.compactMap(\.entry).filter { entry in !entry.isDirectory }.map(\.path))
        XCTAssertTrue(shownFiles.isSubset(of: host.library.visiblePreviews.paths))
        XCTAssertLessThan(host.library.visiblePreviews.count, 80)
        host.grid.endShowing()
        XCTAssertEqual(host.library.visiblePreviews.count, 0)
        XCTAssertEqual(host.library.visibleNotePages.count, 0)
    }

    // MARK: Opening and choosing

    func testATapOpensATileAndWhileChoosingChoosesIt() async throws {
        let host = try await showGrid()
        window = host.window
        await tap(try host.cell("Folder 001"))
        try await waitUntil("the tapped folder opens") { host.asked.opened.map(\.rawValue) == ["Folder 001"] }

        host.beginSelecting()
        XCTAssertEqual(try host.cell("Folder 002").selectionMark.selection, .unchosen)
        await tap(try host.cell("Folder 002"))
        try await waitUntil("the tapped folder is chosen") { host.selection.chosenPaths.map(\.rawValue) == ["Folder 002"] }
        XCTAssertEqual(try host.cell("Folder 002").selectionMark.selection, .chosen)
        await tap(try host.cell("Folder 002"))
        try await waitUntil("another tap takes it out again") { host.selection.chosenCount == 0 }
        XCTAssertEqual(host.asked.opened.count, 1, "Nothing opens while tiles are chosen.")
        host.endSelecting()
        XCTAssertEqual(try host.cell("Folder 002").selectionMark.selection, .notSelecting)
    }

    // MARK: VoiceOver

    func testVoiceOverReadsATileAsBeforeAndActsOnIt() async throws {
        let host = try await showGrid()
        host.asked.isBookmarked = { path in path.rawValue == "Folder 001" }
        host.update()
        let cell = try host.cell("Folder 001")
        let entry = try host.entry("Folder 001")
        try await waitUntil("the folder's items are counted") { host.library.folderItemCounts.counts[entry.path] != nil }
        XCTAssertTrue(cell.isAccessibilityElement)
        XCTAssertEqual(cell.accessibilityLabel, "Folder 001, Folder, \(try XCTUnwrap(LibraryMixedFolder.folderStyles[1]).spokenDescription), 0 items")
        XCTAssertEqual(cell.accessibilityValue, "Bookmarked")
        XCTAssertEqual(cell.accessibilityTraits, .button)
        XCTAssertEqual(cell.accessibilityHint, "")
        let expectedActions = host.workspace.libraryEntryPresentation { _, _ in }.accessibilityActions(entry).map(\.title) + ["Customize Folder"]
        XCTAssertEqual(cell.accessibilityCustomActions?.map(\.name), expectedActions)
        XCTAssertTrue(cell.accessibilityActivate())
        XCTAssertEqual(host.asked.opened.map(\.rawValue), ["Folder 001"])

        host.beginSelecting()
        XCTAssertEqual(cell.accessibilityHint, "Selects it.")
        XCTAssertEqual(cell.accessibilityCustomActions?.count, 0, "The bar over the grid holds the actions while tiles are chosen.")
        XCTAssertTrue(cell.accessibilityActivate())
        XCTAssertEqual(cell.accessibilityTraits, [.button, .selected])
        XCTAssertEqual(cell.accessibilityHint, "Deselects it.")
    }

    /// VoiceOver goes through the tiles in the order shown, row by row.
    func testVoiceOverReachesTheTilesInTheirOrder() async throws {
        let host = try await showGrid()
        let labels = accessibilityElements(in: host.collectionView).compactMap(\.accessibilityLabel)
        let names = labels.map { label in String(label.prefix(10)) }.filter { name in name.hasPrefix("Folder ") }
        XCTAssertGreaterThan(names.count, 10)
        XCTAssertEqual(names, names.sorted())
        XCTAssertEqual(names.first, "Folder 000")
    }

    // MARK: Menus and customizing

    private func titles(of menu: UIMenu?) -> [[String]] {
        (menu?.children ?? []).map { section in (section as? UIMenu)?.children.map(\.title) ?? [section.title] }
    }

    func testATilesMenuIsTheFileTreesWithCustomizeFolderFirst() async throws {
        let host = try await showGrid()
        let surroundings = VaultEntryMenuSurroundings(supportsMultipleWindows: true)
        let presentation = host.workspace.libraryEntryPresentation { _, _ in }
        let folder = try host.entry("Folder 001"), file = try XCTUnwrap(host.library.items.first { entry in !entry.isDirectory })
        XCTAssertEqual(titles(of: host.grid.menu(of: folder)),
                       [["Customize Folder…"]] + presentation.menu(folder).sections(in: surroundings).map { section in section.items.map(\.title) })
        XCTAssertEqual(titles(of: host.grid.menu(of: file)),
                       presentation.menu(file).sections(in: surroundings).map { section in section.items.map(\.title) })
        XCTAssertEqual(titles(of: host.grid.menu(of: folder)).last, ["Delete"])

        let indexPath = IndexPath(item: 1, section: 0)
        XCTAssertNotNil(host.grid.collectionView(host.collectionView, contextMenuConfigurationForItemsAt: [indexPath], point: .zero))
        host.beginSelecting()
        XCTAssertNil(host.grid.collectionView(host.collectionView, contextMenuConfigurationForItemsAt: [indexPath], point: .zero))
    }

    func testChoosingAMenuEntryDoesWhatItSays() async throws {
        let host = try await showGrid()
        let actions = (host.grid.menu(of: try host.entry("Folder 001"))?.children ?? []).compactMap { section in section as? UIMenu }.flatMap(\.children)
        let bookmark = try XCTUnwrap(actions.first { action in action.title == VaultEntryAction.bookmark.title(otherSideTitle: "") } as? UIAction)
        bookmark.performWithSender(nil, target: nil)
        let folder = try VaultPath("Folder 001")
        try await waitUntil("the folder is a favorite") { host.workspace.isBookmarked(folder) }
        let customize = try XCTUnwrap(actions.first { action in action.title == "Customize Folder…" } as? UIAction)
        customize.performWithSender(nil, target: nil)
        let customized = try XCTUnwrap(host.asked.customized.first)
        XCTAssertEqual(customized.folder.rawValue, "Folder 001")
        let tile = try host.cell("Folder 001"), tileFrame = tile.convert(tile.bounds, to: host.window)
        XCTAssertEqual(customized.tileFrame.minX, tileFrame.minX, accuracy: 0.5, "The folder's settings open from its tile.")
        XCTAssertEqual(customized.tileFrame.minY, tileFrame.minY, accuracy: 0.5)
        XCTAssertEqual(customized.tileFrame.width, tileFrame.width, accuracy: 0.5)
        XCTAssertEqual(customized.tileFrame.height, tileFrame.height, accuracy: 0.5)
    }

    // MARK: Dragging and dropping

    func testADragCarriesTheTileOrEveryChosenOne() async throws {
        let host = try await showGrid()
        XCTAssertEqual(try host.grid.draggedItems(from: host.entry("Folder 001")).count, 1)
        host.beginSelecting()
        for name in ["Folder 003", "Folder 001", "Folder 002"] { host.choose(try VaultPath(name)) }
        let items = host.grid.draggedItems(from: try host.entry("Folder 002"))
        var paths: [String] = []
        for item in items {
            let transfer = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<VaultItemTransfer, any Error>) in
                _ = item.itemProvider.loadTransferable(type: VaultItemTransfer.self) { result in continuation.resume(with: result) } // Its progress is not shown.
            }
            paths.append(transfer.path)
        }
        XCTAssertEqual(paths, ["Folder 002", "Folder 001", "Folder 003"], "The tile under the finger first, then the others as listed.")
        XCTAssertEqual(host.grid.draggedItems(from: try host.entry("Folder 004")).count, 1, "A tile that is not chosen goes alone.")
    }

    func testADropGoesToTheFolderUnderItOrTheFolderShown() async throws {
        let host = try await showGrid()
        let dropping = host.grid.dropping
        let folderCell = try host.cell("Folder 001")
        dropping.moveTarget(to: folderCell.center)
        XCTAssertTrue(folderCell.isDropTargeted)
        XCTAssertFalse(host.asked.isDropTargeted, "The folder's tile takes the drop, not the folder shown.")
        dropping.moveTarget(to: CGPoint(x: 2, y: 2))
        XCTAssertFalse(folderCell.isDropTargeted)
        XCTAssertTrue(host.asked.isDropTargeted)

        let provider = NSItemProvider(object: "made up" as NSString)
        dropping.receive([provider], at: folderCell.center)
        dropping.receive([provider], at: CGPoint(x: 2, y: 2))
        XCTAssertEqual(host.asked.drops.map(\.folder), [try VaultPath("Folder 001"), .root])
        XCTAssertFalse(host.asked.isDropTargeted, "The ring goes with the drop.")
        XCTAssertFalse(folderCell.isDropTargeted)
        host.scroll(to: 4_000)
        let fileCell = try XCTUnwrap(host.cells.first { cell in cell.entry?.isDirectory == false })
        dropping.receive([provider], at: fileCell.center)
        XCTAssertEqual(host.asked.drops.last?.folder, .root, "A file takes no drop: the folder shown does.")
    }

    // MARK: Place

    /// A file that goes, below what is read or above it, leaves the scroll place alone.
    func testAListingThatChangesKeepsTheScrollPlace() async throws {
        let host = try await showGrid()
        for offset in stride(from: CGFloat(0), through: 2_000, by: 500) { host.scroll(to: offset) }
        let offsetBefore = host.collectionView.contentOffset.y
        XCTAssertGreaterThan(offsetBefore, 1_500)
        let vault = try XCTUnwrap(host.workspace.store).root
        for (removedName, remainingCount) in [(Self.fileName(179), 239), ("Folder 001", 238)] {
            try FileManager.default.removeItem(at: vault.appendingPathComponent(removedName))
            await host.listAgain()
            XCTAssertEqual(host.library.items.count, remainingCount)
            XCTAssertEqual(host.collectionView.numberOfItems(inSection: 0), remainingCount)
            XCTAssertEqual(host.collectionView.contentOffset.y, offsetBefore, accuracy: 1, removedName)
            checkTheTilesShownNamesOnly(in: host)
        }
    }

    /// Another order has as many tiles but other ones in each row: a row is as high as its own highest tile.
    func testAnotherOrderMeasuresTheRowsAgain() async throws {
        // Names of two lines come first by name and last the other way round.
        let host = try await showGrid(folderCount: 0, fileCount: 40) { fileNumber in
            String(format: fileNumber < 10 ? "Tile %03d with a name long enough for two lines.md" : "Tile %03d.md", fileNumber)
        }
        checkTheRowsFollowEachOther(in: host)
        host.scrollToEnd()
        checkTheRowsFollowEachOther(in: host)
        let firstPath = host.library.items[0].path
        await host.listAgain(sortOrder: .alphabeticalReverse)
        XCTAssertEqual(host.library.items.last?.path, firstPath)
        host.scroll(to: 0)
        checkTheRowsFollowEachOther(in: host)
        host.scrollToEnd()
        checkTheRowsFollowEachOther(in: host)
        checkTheTilesShownNamesOnly(in: host)
    }

    /// Each row starts at one height, `rowSpacingPoints` under the lowest tile of the row before.
    private func checkTheRowsFollowEachOther(in host: LibraryGridTestHost) {
        let rows = Dictionary(grouping: host.cells) { cell in cell.frame.minY }.sorted { first, second in first.key < second.key }
        XCTAssertGreaterThan(rows.count, 2)
        for (row, nextRow) in zip(rows, rows.dropFirst()) {
            let lowestEdge = row.value.map(\.frame.maxY).max() ?? 0
            XCTAssertEqual(nextRow.key, lowestEdge + LibraryGridColumns.rowSpacingPoints, accuracy: 0.5)
        }
        for cell in host.cells { XCTAssertGreaterThanOrEqual(cell.frame.height + 0.5, cell.subtitleLabel.frame.maxY, "The date lies in its tile.") }
    }

    /// From right to left a row starts at the right, the bookmark star stands right of the date and the circle at the left.
    func testTheGridIsMirroredFromRightToLeft() async throws {
        let host = try await showGrid()
        host.beginSelecting()
        let first = try host.cell("Folder 000"), second = try host.cell("Folder 001")
        let firstFrame = first.frame, circleFrame = first.selectionMark.frame
        XCTAssertLessThan(first.frame.minX, second.frame.minX)
        host.isRightToLeft = true
        host.update()
        let mirroredFirst = try host.cell("Folder 000"), mirroredSecond = try host.cell("Folder 001")
        XCTAssertGreaterThan(mirroredFirst.frame.minX, mirroredSecond.frame.minX)
        XCTAssertEqual(mirroredFirst.frame.maxX, host.collectionView.contentSize.width - firstFrame.minX, accuracy: 0.5)
        XCTAssertEqual(mirroredFirst.selectionMark.frame.minX, mirroredFirst.bounds.width - circleFrame.maxX, accuracy: 0.5)
    }

    /// iPhone Duo half open like a book: no tile lies across the fold, and flat again the grid is the one it was.
    func testNoTileLiesAcrossADisplaysFold() async throws {
        let host = try await showGrid()
        let flatFrames = host.cells.map(\.frame.minX)
        let fold = CGRect(x: 420, y: 0, width: 40, height: 1_000)
        host.columnsBesideFold = try XCTUnwrap(LibraryGridColumns.besideFold(in: [fold], gridWidth: host.collectionView.bounds.width, minimumTileWidth: 140))
        host.update()
        checkTheRowsFollowEachOther(in: host)
        XCTAssertFalse(host.cells.isEmpty)
        for cell in host.cells {
            XCTAssertTrue(cell.frame.maxX <= fold.minX + 0.5 || cell.frame.minX >= fold.maxX - 0.5, "\(cell.frame) lies across the fold.")
        }
        XCTAssertTrue(host.cells.contains { cell in cell.frame.minX < fold.minX })
        XCTAssertTrue(host.cells.contains { cell in cell.frame.minX > fold.maxX })

        host.columnsBesideFold = nil
        host.update()
        XCTAssertEqual(Set(host.cells.map(\.frame.minX)), Set(flatFrames))
    }

    /// A window that gets narrower measures the names again in the narrower tiles.
    func testANarrowerWindowLaysTheTilesOutAgain() async throws {
        let host = try await showGrid(folderCount: 0, fileCount: 40)
        host.collectionView.frame.size.width = 560
        host.layOut()
        checkTheRowsFollowEachOther(in: host)
        for cell in host.cells {
            XCTAssertGreaterThanOrEqual(cell.nameLabel.frame.minX, 0)
            XCTAssertLessThanOrEqual(cell.nameLabel.frame.maxX, cell.bounds.width)
        }
    }

    private func checkTheTilesShownNamesOnly(in host: LibraryGridTestHost) {
        for cell in host.cells {
            guard let indexPath = host.collectionView.indexPath(for: cell) else { continue }
            XCTAssertEqual(cell.entry, host.library.items[indexPath.item])
            XCTAssertEqual(cell.nameLabel.text, host.workspace.preferences.displayName(for: host.library.items[indexPath.item].path))
        }
    }

    /// The tile chosen last is brought on screen whole.
    func testATileChosenOffScreenIsScrolledIntoView() async throws {
        let host = try await showGrid()
        host.beginSelecting()
        let path = host.library.items[200].path
        host.choose(path)
        try await waitUntil("the chosen tile is on screen", timeoutSeconds: 10) {
            host.layOut()
            guard let cell = host.cells.first(where: { cell in cell.entry?.path == path }) else { return false }
            return host.collectionView.bounds.insetBy(dx: 0, dy: -1).contains(cell.frame)
        }
    }

    // MARK: A note's page

    /// The page drawn off the main thread is the page `LibraryNotePage` shows in the menu's preview and the tab overview.
    func testANotesPageIsDrawnAsTheReadingPageIs() async throws {
        try await assertTheDrawnPageIsTheReadingPage(ofNote: LibraryMixedFolder.noteText(numbered: 1), inVaultFrom: .leftToRight)
        let numbersAndLetters = "# 12\n\n3 + 4\n\n- 5\n- [ ] 6\n\n> 7\n\nA line of text.\n\nمرحبا بالعالم\n"
        for side in [LayoutDirection.leftToRight, .rightToLeft] { try await assertTheDrawnPageIsTheReadingPage(ofNote: numbersAndLetters, inVaultFrom: side) }
    }

    private func assertTheDrawnPageIsTheReadingPage(ofNote text: String, inVaultFrom side: LayoutDirection) async throws {
        let summary = NotePreviewSummary.summary(ofPrefix: text, isWholeFile: true)
        let pageHeight: CGFloat = 480
        let pageWidth = pageHeight * LibraryNotePage.portraitAspectRatio
        let accentColor = Color.blue.resolve(in: EnvironmentValues())
        let drawnPage = await LibraryNotePagePicture.page(of: .note(summary, picture: nil),
                                                          appearance: LibraryNotePageAppearance(pixelHeight: Int(pageHeight), accentColor: accentColor,
                                                                                                isRightToLeft: side == .rightToLeft))
        let renderer = ImageRenderer(content: LibraryNotePage(summary: summary, picture: nil, displayScale: 1)
            .frame(width: pageWidth, height: pageHeight).tint(.blue).environment(\.colorScheme, .light).environment(\.vaultSide, side))
        renderer.scale = 1
        let drawn = UIImage(cgImage: try XCTUnwrap(drawnPage)), read = try XCTUnwrap(renderer.uiImage)
        for (name, picture) in [("The drawn page", drawn), ("The reading page", read)] {
            let attachment = XCTAttachment(image: picture)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let difference = try meanDifference(between: drawn, and: read, size: CGSize(width: pageWidth.rounded(), height: pageHeight))
        print("LibraryCollectionGridHostedTests the drawn page differs from the reading page by \(difference) on average")
        XCTAssertLessThan(difference, 0.05)
    }

    /// How far apart two pictures' greys are on average, from 0 to 1, after both are blurred a little: the two draw text with
    /// edges placed differently within a pixel.
    private func meanDifference(between first: UIImage, and second: UIImage, size: CGSize) throws -> Double {
        let sampled = CGSize(width: (size.width / 4).rounded(), height: (size.height / 4).rounded())
        let firstGreys = try greys(of: first, size: sampled), secondGreys = try greys(of: second, size: sampled)
        let total = zip(firstGreys, secondGreys).reduce(0) { sum, pair in sum + abs(Int(pair.0) - Int(pair.1)) }
        return Double(total) / Double(firstGreys.count) / 255
    }

    private func greys(of image: UIImage, size: CGSize) throws -> [UInt8] {
        let width = Int(size.width), height = Int(size.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(origin: .zero, size: size))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: pixels, count: width * height))
    }
}
#endif
