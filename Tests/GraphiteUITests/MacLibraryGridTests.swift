/**
 * File: MacLibraryGridTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The library's grid on the Mac: tiles reused as it scrolls and each showing its own file, clicks, menus, drags,
 *              drops, renaming in place and the place it is scrolled to.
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

@MainActor
final class MacLibraryGridTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var host: MacLibraryGridTestHost?

    override func setUp() async throws { _ = NSApplication.shared }

    override func tearDown() async throws {
        host?.close()
        host = nil
        testBed.tearDown()
    }

    /// Six folders and `fileCount` files, whose previews are pictures, notes, clouds and kinds in turn.
    private func showGrid(fileCount: Int = 300, size: CGSize = CGSize(width: 900, height: 700),
                          fileName: (Int) -> String = { number in String(format: "Tile %03d.md", number) }) async throws -> MacLibraryGridTestHost {
        var files = Dictionary(uniqueKeysWithValues: (0..<fileCount).map { number in (fileName(number), "Text.") })
        for number in 1...6 { files["Folder \(number)/Inside.md"] = "Text." }
        let (workspace, _) = try await testBed.openedWorkspace(files: files)
        let picture = try Self.picture(), summary = NotePreviewSummary(blocks: [.heading(level: 1, text: "Heading"), .paragraph("A paragraph of the note.")],
                                                                             firstPictureTarget: nil)
        let host = try await MacLibraryGridTestHost(workspace: workspace, size: size) { path, _ in
            switch (Int(path.stem.filter(\.isNumber)) ?? 0) % 4 {
            case 0: .note(summary, picture: nil)
            case 1: .picture(picture)
            case 2: .notDownloaded
            default: .kindIcon
            }
        }
        self.host = host
        return host
    }

    private static func picture() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        return try XCTUnwrap(context.makeImage())
    }

    private func checkTheTilesShown(in host: MacLibraryGridTestHost, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(host.visibleTiles.count, 8, file: file, line: line)
        for tile in host.visibleTiles {
            guard let entry = tile.entry else { XCTFail("A tile without a file.", file: file, line: line); continue }
            let name = entry.path.rawValue
            XCTAssertEqual(tile.caption.words?.name, host.workspace.preferences.displayName(for: entry.path), file: file, line: line)
            XCTAssertEqual(tile.caption.words?.subtitle, LibraryTileWording.subtitle(of: entry, in: host.library, sortOrder: .alphabetical), name, file: file, line: line)
            XCTAssertEqual(tile.caption.words?.isBookmarked, name.hasPrefix("Tile 01"), name, file: file, line: line)
            XCTAssertEqual(tile.selection, LibraryTileSelection(of: entry.path, in: host.selection), name, file: file, line: line)
            guard !entry.isDirectory else { XCTAssertEqual(tile.artwork.shown, .folder, name, file: file, line: line); continue }
            switch host.library.visiblePreviews[entry.path] {
            case .picture(let picture): XCTAssertTrue(tile.artwork.picture === picture, name, file: file, line: line)
            case .note:
                XCTAssertNotNil(host.library.visibleNotePages[entry.path], "\(name): the page is drawn with the preview.", file: file, line: line)
                XCTAssertTrue(tile.artwork.picture === host.library.visibleNotePages[entry.path], name, file: file, line: line)
            case .notDownloaded: XCTAssertEqual(tile.artwork.shown, .kindIcon(systemImage: "icloud.and.arrow.down", caption: "In iCloud"), name, file: file, line: line)
            case .kindIcon: XCTAssertEqual(tile.artwork.shown, .kindIcon(systemImage: "doc.text", caption: nil), name, file: file, line: line)
            case nil: XCTFail("\(name) has no preview.", file: file, line: line)
            }
        }
    }

    // MARK: Tiles

    func testEveryTileShowsItsOwnFileWhileTheGridIsScrolled() async throws {
        let host = try await showGrid()
        for height in [0, 700, 2_900, 9_000, 1_200, 0] as [CGFloat] {
            host.scroll(to: height)
            try await host.waitForPreviews()
            checkTheTilesShown(in: host)
        }
    }

    /// Scrolling through 300 files makes no more views than a screen and what lies just beyond it hold, and the library is told
    /// which files those are.
    func testScrollingReusesTheTiles() async throws {
        let host = try await showGrid()
        for height in stride(from: CGFloat(0), through: 12_000, by: 150) { host.scroll(to: height) }
        XCTAssertLessThan(host.grid.subviews.count, 60)
        try await host.waitForPreviews()
        XCTAssertLessThan(host.library.visiblePreviews.count, 60)
        let shownFiles = Set(host.visibleTiles.compactMap(\.entry).filter { entry in !entry.isDirectory }.map(\.path))
        XCTAssertTrue(shownFiles.isSubset(of: host.library.visiblePreviews.paths))
        host.grid.endShowing()
        XCTAssertEqual(host.library.visiblePreviews.count, 0)
        XCTAssertEqual(host.library.visibleNotePages.count, 0)
    }

    /// The Mac's rows start one distance under the tallest tile of the row before, and mirror from right to left.
    func testTheRowsFollowEachOtherAndMirrorFromRightToLeft() async throws {
        let host = try await showGrid(fileCount: 40) { number in
            String(format: number % 7 == 0 ? "Tile %03d with a name long enough for two lines.md" : "Tile %03d.md", number)
        }
        let rows = Dictionary(grouping: host.visibleTiles, by: \.frame.minY).sorted { first, second in first.key < second.key }
        XCTAssertGreaterThan(rows.count, 2)
        for (row, nextRow) in zip(rows, rows.dropFirst()) {
            XCTAssertEqual(nextRow.key, (row.value.map(\.frame.maxY).max() ?? 0) + LibraryGridColumns.rowSpacingPoints, accuracy: 0.5)
        }
        let firstEntry = try XCTUnwrap(host.library.items.first), leftEdge = try host.tile(firstEntry.path.rawValue).frame.minX
        XCTAssertLessThan(leftEdge, 100)
        host.isRightToLeft = true
        host.update()
        XCTAssertEqual(try host.tile(firstEntry.path.rawValue).frame.maxX, host.grid.bounds.width - leftEdge, accuracy: 0.5)
    }

    /// The count comes without the library drawing again.
    func testAFolderSaysHowManyItemsItHoldsOnceTheyAreCounted() async throws {
        let host = try await showGrid(fileCount: 10)
        let tile = try host.tile("Folder 1")
        try await waitUntil("the folder's items are counted") { tile.caption.words?.subtitle == "1 item" }
    }

    /// SwiftUI waits for what is read while it updates the grid. What the tiles read then asked for the next update, which read it
    /// again: the library's first change kept the main thread busy without end.
    func testWhatTheTilesReadAsksForNoUpdateOfTheGrid() async throws {
        let host = try await showGrid(fileCount: 20)
        let folder = try VaultPath("Folder 1"), inputs = try XCTUnwrap(host.grid.inputs), accentColor = Color.blue.resolve(in: EnvironmentValues())
        let asksForAnUpdate = expectation(description: "SwiftUI is asked to update the grid")
        asksForAnUpdate.isInverted = true
        withObservationTracking { host.grid.show(inputs, displayScale: 2, accentColor: accentColor) } onChange: { asksForAnUpdate.fulfill() }
        host.layOut()
        host.grid.show(inputs, displayScale: 2, accentColor: accentColor)
        host.layOut()
        await host.library.setStyle(FolderStyle(color: .green), for: folder)
        XCTAssertEqual(host.library.folderLooks.shownLook(of: folder).style?.color, .green)
        await fulfillment(of: [asksForAnUpdate], timeout: 0.2)
    }

    // MARK: Clicks

    func testAClickHighlightsAtOnceAndADoubleClickOpens() async throws {
        let host = try await showGrid(fileCount: 20)
        let tile = try host.tile("Folder 2")
        try host.click(tile)
        XCTAssertEqual(host.asked.choices, [.replace], "Once, as the button goes down.")
        XCTAssertEqual(tile.selection, .highlighted)
        XCTAssertEqual(host.asked.opened, [])
        try host.click(tile, count: 2)
        XCTAssertEqual(host.asked.opened, [try VaultPath("Folder 2")])

        host.asked.choices = []
        try host.click(try host.tile("Folder 3"), modifiers: .command)
        try host.click(try host.tile("Folder 5"), modifiers: .shift)
        XCTAssertEqual(host.asked.choices, [.toggle, .extendRange])
        // One of several chosen tiles is chosen alone when the button comes up on it, not where a drag may begin.
        try host.click(try host.tile("Folder 4"), movement: CGSize(width: 900, height: 0))
        XCTAssertEqual(host.asked.choices, [.toggle, .extendRange])
        try host.click(try host.tile("Folder 4"))
        XCTAssertEqual(host.selection.chosenPaths, [try VaultPath("Folder 4")])
    }

    func testVoiceOverReachesTheTilesInTheirOrderAndPressesThem() async throws {
        let host = try await showGrid(fileCount: 20)
        host.scroll(to: 200)
        host.scroll(to: 0)
        let tiles = try XCTUnwrap(host.grid.accessibilityChildren() as? [MacLibraryTile])
        XCTAssertEqual(tiles.compactMap(\.entry), Array(host.library.items.prefix(tiles.count)))
        let folder = try host.tile("Folder 1")
        XCTAssertEqual(folder.accessibilityLabel()?.hasPrefix("Folder 1, Folder"), true)
        XCTAssertTrue(folder.accessibilityCustomActions()?.contains { action in action.name == "Customize Folder" } == true)
        XCTAssertTrue(folder.accessibilityPerformPress())
        XCTAssertEqual(host.asked.opened, [try VaultPath("Folder 1")])
        host.selection.begin()
        host.update()
        XCTAssertEqual(folder.accessibilityHelp(), "Selects it.")
        XCTAssertTrue(folder.accessibilityPerformPress())
        XCTAssertTrue(folder.isAccessibilitySelected())
        XCTAssertEqual(folder.accessibilityCustomActions()?.map(\.name), ["Customize Folder"], "The other actions are those of one file.")
    }

    func testAFoldersMenuIsTheFileTreesWithCustomizeFolderFirst() async throws {
        let host = try await showGrid(fileCount: 20)
        let entry = try XCTUnwrap(host.tile("Folder 2").entry)
        let menu = try XCTUnwrap(host.grid.menu(of: entry))
        let expected = host.workspace.libraryEntryPresentation { _, _ in }.menu(entry).sections(in: VaultEntryMenuSurroundings()).map { section in section.items.map(\.title) }
        XCTAssertEqual(menu.items.map { item in item.isSeparatorItem ? "-" : item.title },
                       ["Customize Folder…"] + expected.flatMap { titles in ["-"] + titles })
        menu.performActionForItem(at: 0)
        XCTAssertEqual(host.asked.customized.first?.folder, entry.path)
        XCTAssertEqual(host.asked.customized.first?.tileFrame, try host.tile("Folder 2").frame)
    }

    // MARK: Dragging and dropping

    func testADragCarriesTheTileOrEveryChosenOne() async throws {
        let host = try await showGrid(fileCount: 20)
        XCTAssertEqual(host.grid.draggingItems(from: try XCTUnwrap(host.tile("Folder 1").entry)).count, 1)
        for name in ["Folder 3", "Folder 1", "Folder 2"] { host.choose(try VaultPath(name)) }
        let items = host.grid.draggingItems(from: try XCTUnwrap(host.tile("Folder 2").entry))
        let carried = try items.map { item in
            let pasteboardItem = try XCTUnwrap(item.item as? NSPasteboardItem)
            let transfer = try JSONDecoder().decode(VaultItemTransfer.self, from: XCTUnwrap(pasteboardItem.data(forType: MacPastedAttachment.vaultItemType)))
            XCTAssertEqual(pasteboardItem.string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent, transfer.path)
            return transfer.path
        }
        XCTAssertEqual(carried, ["Folder 2", "Folder 1", "Folder 3"], "The tile under the pointer first, then the others as listed.")
        XCTAssertEqual(host.library.draggedRawPaths, ["Folder 1", "Folder 2", "Folder 3"])
        XCTAssertEqual(host.grid.draggingItems(from: try XCTUnwrap(host.tile("Folder 4").entry)).count, 1, "A tile that is not chosen goes alone.")
        try await waitUntil("the edits of what is dragged are saved") { host.asked.savedEdits.count == 5 }
    }

    func testADropGoesToTheFolderUnderItOrTheFolderShown() async throws {
        let host = try await showGrid()
        let folderTile = try host.tile("Folder 1"), folderPlace = CGPoint(x: folderTile.frame.midX, y: folderTile.frame.midY), emptyPlace = CGPoint(x: 2, y: 2)
        host.dropping.moveTarget(to: folderPlace)
        XCTAssertTrue(folderTile.isDropTargeted)
        XCTAssertFalse(host.asked.isDropTargeted, "The folder's tile takes the drop, not the folder shown.")
        host.dropping.moveTarget(to: emptyPlace)
        XCTAssertFalse(folderTile.isDropTargeted)
        XCTAssertTrue(host.asked.isDropTargeted)

        let provider = NSItemProvider(object: "made up" as NSString)
        XCTAssertTrue(host.dropping.receive([provider], at: folderPlace))
        XCTAssertTrue(host.dropping.receive([provider], at: emptyPlace))
        XCTAssertEqual(host.asked.drops.map(\.folder), [try VaultPath("Folder 1"), .root])
        XCTAssertFalse(host.asked.isDropTargeted, "The ring goes with the drop.")
        host.scroll(to: 4_000)
        let fileTile = try XCTUnwrap(host.visibleTiles.first)
        XCTAssertTrue(host.dropping.receive([provider], at: CGPoint(x: fileTile.frame.midX, y: fileTile.frame.midY - host.scrollHeight)))
        XCTAssertEqual(host.asked.drops.last?.folder, .root, "A file takes no drop: the folder shown does.")
    }

    func testAFolderHeldUnderADragOpensUnlessItIsDraggedItself() async throws {
        let host = try await showGrid(fileCount: 20)
        let clock = ManualClock()
        host.dropping.clock = clock
        let place = { (name: String) in
            let tile = try host.tile(name)
            return CGPoint(x: tile.frame.midX, y: tile.frame.midY)
        }
        host.library.draggedRawPaths = ["Folder 2"]
        host.dropping.moveTarget(to: try place("Folder 2"))
        XCTAssertEqual(clock.pendingSleepCount, 0)
        host.dropping.moveTarget(to: try place("Folder 1"))
        try await waitUntil("the folder waits for the drag to rest") { clock.pendingSleepCount == 1 }
        clock.advance(by: FolderSpringLoading.delay)
        try await waitUntil("the folder opens") { host.asked.opened == [try VaultPath("Folder 1")] }
    }

    // MARK: The look

    /// Names and dates take the room SwiftUI gives them, as the tiles did when SwiftUI drew them.
    func testANameIsAsHighAsSwiftUIDrawsIt() {
        let metrics = MacLibraryTileMetrics(textScale: 1, displayScale: 2)
        for name in ["Plain", "Course of the third semester with a very long name that wraps", "Two words that wrap onto two lines"] {
            let text = Text(name).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.center).frame(width: 140)
                .environment(\.displayScale, 2)
            let height = metrics.nameSize(name, tileWidth: 140 + 2 * MacLibraryTileMetrics.cardPadding, accessoryWidth: 0).height
            XCTAssertEqual(height, NSHostingView(rootView: text).fittingSize.height, accuracy: 1, name)
        }
        XCTAssertEqual(metrics.subtitleHeight, NSHostingView(rootView: Text("31 Dec 2026").font(.caption)).fittingSize.height, accuracy: 0.5)
    }

    /// The letters of these scripts are higher than Latin ones, and two lines of them had no room.
    func testANameInAScriptOfHighLettersTakesTwoLines() {
        let metrics = MacLibraryTileMetrics(textScale: 1, displayScale: 2)
        let width = 140 + 2 * MacLibraryTileMetrics.cardPadding
        let latinHeight = metrics.nameSize("Two words that wrap onto two lines", tileWidth: width, accessoryWidth: 0).height
        for name in ["\u{7B2C}\u{4E00}\u{5B66}\u{671F}\u{8BFE}\u{7A0B}\u{7B14}\u{8BB0}\u{7B2C}\u{4E00}\u{5B66}\u{671F}\u{8BFE}\u{7A0B}\u{7B14}\u{8BB0}",
                     String(repeating: "\u{0E20}\u{0E32}\u{0E29}\u{0E32}\u{0E44}\u{0E17}\u{0E22} ", count: 5)] {
            XCTAssertEqual(metrics.nameSize(name, tileWidth: width, accessoryWidth: 0).height, latinHeight, name)
        }
    }

    /// A callout's colors are AppKit's, which SwiftUI resolves on the main thread alone: the page of a note with one never came.
    func testANoteWithACalloutHasItsPageDrawnOffTheMainThread() throws {
        let summary = NotePreviewSummary(blocks: [.callout(type: "warning", title: "Careful"), .task(isDone: true, depth: 0, text: "Done")], firstPictureTarget: nil)
        let appearance = LibraryNotePageAppearance(pixelHeight: 400, accentColor: Color.blue.resolve(in: EnvironmentValues()))
        let drawn = expectation(description: "the page is drawn")
        DispatchQueue.global().async {
            XCTAssertNotNil(LibraryNotePagePicture.draw(summary, picture: nil, appearance: appearance))
            drawn.fulfill()
        }
        // The main thread stands still meanwhile, as in a busy app.
        XCTAssertEqual(XCTWaiter.wait(for: [drawn], timeout: 10, enforceOrder: false), .completed)
    }

    /// A symbol in a color that lets through what is under it lets through as much as the words beside it.
    func testASymbolIsDrawnWithItsColorsOpacityOnce() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSImage(systemSymbolName: "square.fill", accessibilityDescription: nil)?
            .drawSymbol(in: CGRect(x: 0, y: 0, width: 40, height: 40), color: .black.withAlphaComponent(0.5))
        NSGraphicsContext.restoreGraphicsState()
        XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: 20, y: 20)).alphaComponent, 0.5, accuracy: 0.02)
    }

    /// Pages of words alone take one byte for a pixel; a page with a color keeps it.
    func testAPageWithoutColorTakesAQuarterOfTheMemory() throws {
        let appearance = LibraryNotePageAppearance(pixelHeight: 400, accentColor: Color.blue.resolve(in: EnvironmentValues()))
        let words = NotePreviewSummary(blocks: [.task(isDone: false, depth: 0, text: "To do")], firstPictureTarget: nil)
        let colored = NotePreviewSummary(blocks: [.task(isDone: true, depth: 0, text: "Done")], firstPictureTarget: nil)
        let plainPage = try XCTUnwrap(LibraryNotePagePicture.draw(words, picture: nil, appearance: appearance))
        let coloredPage = try XCTUnwrap(LibraryNotePagePicture.draw(colored, picture: nil, appearance: appearance))
        XCTAssertEqual(plainPage.bitsPerPixel, 8)
        XCTAssertEqual(coloredPage.bitsPerPixel, 32, "A finished task has its box in the accent color.")
        XCTAssertEqual(plainPage.width, coloredPage.width)
        // The one-byte page has the grays of the words, on white.
        let bitmap = NSBitmapImageRep(cgImage: plainPage)
        let whites = (0..<bitmap.pixelsHigh).map { row in (0..<bitmap.pixelsWide).map { column in bitmap.colorAt(x: column, y: row)?.whiteComponentOfGray ?? 0 }.min() ?? 0 }
        XCTAssertLessThan(try XCTUnwrap(whites.min()), 0.6)
        XCTAssertEqual(try XCTUnwrap(whites.last), 1, accuracy: 0.01)
    }

    // MARK: Renaming

    /// The name is a field in its own tile, which stays while the grid is scrolled away from it.
    func testATileRenamedOffScreenIsShownAndKeepsItsField() async throws {
        let host = try await showGrid()
        let entry = host.library.items[250], naming = LibraryTileNaming()
        naming.renamingPath = entry.path
        host.renaming = (entry.path, naming.renaming(of: entry, namesInFolder: [], rename: { _, _ in }, ended: { _ in }))
        host.update()
        let tile = try host.tile(entry.path.rawValue)
        XCTAssertNotNil(tile.nameField)
        XCTAssertTrue(tile.caption.isHidden)
        host.scroll(to: 0)
        XCTAssertTrue(host.grid.tiles[entry.path] === tile, "What was typed is not lost with the tile.")
        host.renaming = nil
        host.update()
        XCTAssertNil(tile.nameField)
        XCTAssertFalse(tile.caption.isHidden)
        host.scroll(to: 100)
        XCTAssertNil(host.grid.tiles[entry.path])
    }

    /// Why a name cannot be used is longer than a tile is wide: it wraps under the field, which grows upwards in its tile.
    func testWhyANameIsRefusedIsReadInTheTile() async throws {
        let host = try await showGrid(fileCount: 20)
        let entry = try XCTUnwrap(host.tile("Tile 001.md").entry), naming = LibraryTileNaming()
        var renamed: [String] = []
        naming.renamingPath = entry.path
        host.renaming = (entry.path, naming.renaming(of: entry, namesInFolder: ["Tile 002.md"], rename: { _, name in renamed.append(name) }, ended: { _ in }))
        host.update()
        let tile = try host.tile("Tile 001.md"), field = try XCTUnwrap(tile.nameField)
        try await waitUntil("the name is typed in") { self.hostEditor(in: host) != nil }
        let usableHeight = field.frame.height
        let editor = try XCTUnwrap(hostEditor(in: host))
        editor.selectAll(nil)
        editor.insertText("Tile 002", replacementRange: editor.selectedRange())
        try await waitUntil("the refusal is shown") {
            host.layOut()
            return field.frame.height > usableHeight + 10
        }
        XCTAssertEqual(field.frame.width, tile.bounds.width)
        XCTAssertEqual(field.frame.maxY, tile.bounds.maxY, accuracy: 0.5)
        XCTAssertLessThanOrEqual(field.fittingSize.width, tile.bounds.width + 0.5)
        XCTAssertTrue(renamed.isEmpty)
        // The library draws again while the name is typed: the same field stays, with what is in it.
        host.update()
        XCTAssertTrue(tile.nameField === field)
        XCTAssertEqual(hostEditor(in: host)?.string, "Tile 002")
    }

    private func hostEditor(in host: MacLibraryGridTestHost) -> NSTextView? { host.window.firstResponder as? NSTextView }

    // MARK: Place

    /// A grid that leaves is updated once more, with the files of the folder that comes: it wrote its own place into that one's.
    func testAGridThatLeavesKeepsItsPlaceOutOfTheNextFolder() async throws {
        let host = try await showGrid()
        host.scroll(to: 2_000)
        XCTAssertNotNil(host.library.scrollPlaces.place(in: .root))
        let nextFolder = try VaultPath("Folder 1")
        await host.library.show(nextFolder)
        host.update()
        host.grid.endShowing()
        XCTAssertNil(host.library.scrollPlaces.place(in: nextFolder))
        XCTAssertNotNil(host.library.scrollPlaces.place(in: .root))
    }

    func testATileReachedByAKeyIsScrolledIntoView() async throws {
        let host = try await showGrid()
        for position in [200, 3, 305] {
            let path = host.library.items[position].path
            host.choose(path, .replace)
            let frame = try host.tile(path.rawValue).frame, shownPart = host.scrollView.contentView.bounds
            XCTAssertGreaterThanOrEqual(frame.minY, shownPart.minY - 0.5)
            XCTAssertLessThanOrEqual(frame.maxY, shownPart.maxY + 0.5)
        }
    }

    /// A choice made before the grid had a size, as in a window being opened, ended the app: its rows were not laid out yet.
    func testAFileChosenBeforeTheGridHasASizeIsShownOnceItHas() async throws {
        let host = try await showGrid()
        let scrollView = MacLibraryGridScrollView(), accentColor = Color.blue.resolve(in: EnvironmentValues())
        scrollView.gridView.show(try XCTUnwrap(host.grid.inputs), displayScale: 2, accentColor: accentColor)
        let path = host.library.items[200].path
        host.choose(path, .replace)
        scrollView.gridView.show(try XCTUnwrap(host.grid.inputs), displayScale: 2, accentColor: accentColor)
        XCTAssertTrue(scrollView.gridView.tiles.isEmpty)
        scrollView.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        scrollView.layoutSubtreeIfNeeded()
        let tile = try XCTUnwrap(scrollView.gridView.tiles[path])
        XCTAssertTrue(scrollView.contentView.bounds.contains(tile.frame))
        scrollView.gridView.endShowing()
    }

    /// Each width has another tile first in its row; the grid moved up a little with every step of a window made narrower and wider.
    func testAWindowMadeNarrowerAndWiderAgainKeepsTheScrollPlace() async throws {
        let host = try await showGrid()
        host.scroll(to: 3_000)
        let columns = host.grid.columns.count
        for width in [700.0, 520, 860, 640, 1_000, 900] {
            host.window.setContentSize(CGSize(width: width, height: 700))
            host.layOut()
        }
        XCTAssertEqual(host.grid.columns.count, columns)
        XCTAssertEqual(host.scrollHeight, 3_000, accuracy: 1)
    }

    /// A file that goes, below what is read or above it, leaves the scroll place alone.
    func testAListingThatChangesKeepsTheScrollPlace() async throws {
        let host = try await showGrid()
        for height in stride(from: CGFloat(0), through: 2_000, by: 500) { host.scroll(to: height) }
        XCTAssertEqual(host.scrollHeight, 2_000, accuracy: 1)
        let vault = try XCTUnwrap(host.workspace.store).root
        for removedName in ["Tile 290.md", "Folder 1"] {
            try FileManager.default.removeItem(at: vault.appendingPathComponent(removedName))
            await host.listAgain()
            XCTAssertEqual(host.scrollHeight, 2_000, accuracy: 1, removedName)
            XCTAssertNil(host.grid.tiles[try VaultPath(removedName)])
        }
        try await host.waitForPreviews()
        checkTheTilesShown(in: host)
    }

    /// A window of another width holds other tiles in a row; the one at the top stays there.
    func testANarrowerWindowKeepsTheTileAtTheTop() async throws {
        let host = try await showGrid()
        host.scroll(to: 3_000)
        let topPath = try XCTUnwrap(host.visibleTiles.first?.entry?.path)
        let columnCount = host.grid.columns.count
        host.window.setContentSize(CGSize(width: 500, height: 700))
        host.layOut()
        XCTAssertLessThan(host.grid.columns.count, columnCount)
        XCTAssertTrue(host.visibleTiles.contains { tile in tile.entry?.path == topPath })
        XCTAssertEqual(host.visibleTiles.first?.frame.minY ?? 0, host.scrollHeight, accuracy: 260)
    }
}

private extension NSColor {
    var whiteComponentOfGray: CGFloat? { usingColorSpace(.sRGB)?.redComponent }
}
#endif
