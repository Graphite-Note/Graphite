/**
 * File: MacLibraryGridView.swift
 * ------------------------------
 * Layer: UI
 * Description: The tiles of the library's folder on the Mac: which of them are on screen, where they stand, and the place
 *              the folder is scrolled to.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// The grid of one folder. It holds the tiles on screen and a few rows round them; a tile that is scrolled away is given to
/// a file that comes, so scrolling makes no views.
final class MacLibraryGridView: NSView {
    private(set) var inputs: MacLibraryGridInputs?
    /// The tiles' sizes and fonts at the text size shown; nil before the first update.
    private(set) var metrics: MacLibraryTileMetrics?
    private(set) var accentColor = NSColor.controlAccentColor
    private var resolvedAccentColor: Color.Resolved?
    let folderPictures = LibraryFolderPictures()

    private(set) var columns = LibraryGridColumns(gridWidth: 0, minimumTileWidth: 140, besideFold: nil)
    private var rows = LibraryGridRows(rowCount: 0, estimatedHeight: 0)
    private var tileHeights = LibraryGridTileHeights()
    private var needsMeasuring = true
    /// Whether the tiles still show what the library handed over before.
    private var needsTileUpdate = false
    /// The tiles of the files on screen and near it, by file.
    private(set) var tiles: [VaultPath: MacLibraryTile] = [:]
    /// Tiles that show no file, kept for the next ones.
    private var spareTiles: [MacLibraryTile] = []
    /// Where each file stands in the listing.
    private var positions: [VaultPath: Int] = [:]
    /// Whether the scroll place is being changed here, which lays out no part twice.
    private var isMovingItself = false

    /// The places of the vault's folders, as the grid found them: another vault's library has others by the time this one leaves.
    private var scrollPlaces: LibraryScrollPlaces?
    /// The folder this grid was made for, the only one whose place it notes: a grid that leaves can be updated once more, with the
    /// next folder's files.
    private var ownFolder: VaultPath?
    /// Where the folder was left, until the grid has a size to scroll there in.
    private var placeToReturnTo: LibraryScrollPlace?
    /// The tile kept at the top while the window's width changes, and the scroll height that gave: another width puts another tile
    /// first in its row, which would move the grid a little further with each step.
    private var placeKeptWhileResized: (place: LibraryScrollPlace, height: CGFloat)?
    /// The file chosen or renamed last, until the grid has a size to show it in.
    private var pathToReveal: VaultPath?

    /// How far beyond the visible part tiles are filled, as a share of its height; and from where they are taken away again.
    private static let filledShareBeyondView: CGFloat = 0.25
    private static let keptShareBeyondView: CGFloat = 0.5

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    // MARK: What is shown

    /// Takes what the library hands over. The tiles read it as the scroll view is laid out, in the same pass of the window: what is read
    /// while SwiftUI updates the grid is waited for by SwiftUI too, which then updated the whole grid for a word of one tile, and
    /// without end for what a tile changes as it reads.
    func show(_ newInputs: MacLibraryGridInputs, displayScale: CGFloat, accentColor newAccentColor: Color.Resolved) {
        let previousInputs = inputs
        inputs = newInputs
        if previousInputs == nil {
            scrollPlaces = newInputs.library.scrollPlaces
            ownFolder = newInputs.folder
            placeToReturnTo = scrollPlaces?.place(in: newInputs.folder)
        }
        if newAccentColor != resolvedAccentColor {
            resolvedAccentColor = newAccentColor
            accentColor = NSColor(Color(newAccentColor))
        }
        if metrics?.textScale != newInputs.textScale || metrics?.displayScale != displayScale || metrics?.nameLineLimit != newInputs.nameLineLimit {
            metrics = MacLibraryTileMetrics(textScale: newInputs.textScale, displayScale: displayScale, nameLineLimit: newInputs.nameLineLimit)
            tileHeights.forgetAll()
            needsMeasuring = true
        }
        // Another order puts other tiles in a row, also where their number is the same.
        if previousInputs?.items != newInputs.items {
            // Some network disks keep two spellings of one name apart, which are one path here.
            positions = Dictionary(newInputs.items.enumerated().map { position, entry in (entry.path, position) }, uniquingKeysWith: { first, _ in first })
            needsMeasuring = true
        }
        if previousInputs?.minimumTileWidth != newInputs.minimumTileWidth || previousInputs?.isRightToLeft != newInputs.isRightToLeft { needsMeasuring = true }
        // A grid made anew stays where its folder was left, also with a file chosen elsewhere in it.
        if let previousInputs, let focusPath = newInputs.selection.focusPath, focusPath != previousInputs.selection.focusPath { pathToReveal = focusPath }
        if let renamedPath = newInputs.renaming?.path, renamedPath != previousInputs?.renaming?.path { pathToReveal = renamedPath }
        needsTileUpdate = true
        enclosingScrollView?.needsLayout = true
    }

    /// Hands the tiles, and the library that draws their pages, what `show` took.
    private func updateTiles(_ inputs: MacLibraryGridInputs, metrics: MacLibraryTileMetrics) {
        guard needsTileUpdate else { return }
        needsTileUpdate = false
        if let pageAccentColor = inputs.pageAccentColor ?? resolvedAccentColor {
            inputs.library.drawNotePages(for: LibraryNotePageAppearance(
                pixelHeight: Int((metrics.artworkHeight * metrics.displayScale).rounded()), accentColor: pageAccentColor,
                isRightToLeft: inputs.isRightToLeft || inputs.vaultSide == .rightToLeft))
        }
        for tile in tiles.values { tile.gridDidUpdate() }
    }

    /// The grid leaves the window: its tiles are no longer on screen.
    func endShowing() {
        rememberPlace()
        for path in Array(tiles.keys) { takeAway(path) }
        spareTiles = []
        // Laid out once more before it is gone, it would fill its tiles again.
        inputs = nil
    }

    func entry(at position: Int) -> VaultEntry? { inputs.flatMap { inputs in inputs.items.indices.contains(position) ? inputs.items[position] : nil } }

    func entry(of path: VaultPath) -> VaultEntry? { positions[path].flatMap(entry(at:)) }

    // MARK: Layout

    private var visiblePart: CGRect {
        guard let clipView = enclosingScrollView?.contentView else { return .zero }
        return clipView.bounds
    }

    /// Lays out the columns and rows for the width and the listing shown, then the tiles on screen.
    func layOut() {
        guard let inputs, let metrics, let scrollView = enclosingScrollView, scrollView.contentView.bounds.width > 0 else { return }
        updateTiles(inputs, metrics: metrics)
        let width = scrollView.contentView.bounds.width
        let shownColumns = LibraryGridColumns(gridWidth: width, minimumTileWidth: inputs.minimumTileWidth, besideFold: nil)
        if needsMeasuring || shownColumns != columns {
            // The tile at the top stays there in a window of another width.
            let place = placeToReturnTo ?? (shownColumns == columns ? nil : placeToKeep)
            needsMeasuring = false
            columns = shownColumns
            rows = LibraryGridRows(rowCount: columns.rowCount(itemCount: inputs.items.count), estimatedHeight: metrics.singleLineTileHeight)
            restoreKnownRows()
            fitHeight()
            if let place { scroll(to: place) }
            placeToReturnTo = nil
            fill()
            placeKeptWhileResized = place.map { place in (place, visiblePart.minY) }
        }
        fitHeight()
        fill()
        guard let revealedPath = pathToReveal else { return }
        pathToReveal = nil
        reveal(revealedPath)
    }

    /// Another part of the grid came into view.
    func shownPartDidChange() {
        guard !isMovingItself, inputs != nil, !needsMeasuring else { return }
        fill()
        rememberPlace()
    }

    /// Gives the rows the heights measured before the listing changed, so a file that comes or goes leaves the scroll place where
    /// it was.
    private func restoreKnownRows() {
        guard let items = inputs?.items else { return }
        let columns = columns
        rows.restore((0..<rows.count).map { row in
            var height: CGFloat = 0
            for position in columns.items(inRow: row, itemCount: items.count) {
                guard let tileHeight = tileHeights.known(for: items[position].path, width: columns.width) else { return nil }
                height = max(height, tileHeight)
            }
            return height
        })
    }

    private func fitHeight() {
        guard let clipView = enclosingScrollView?.contentView else { return }
        let insets = clipView.contentInsets
        let size = CGSize(width: clipView.bounds.width, height: max(rows.contentHeight, clipView.bounds.height - insets.top - insets.bottom))
        if frame.size != size { setFrameSize(size) }
    }

    /// Fills the tiles in view and those just beyond it, and takes away the ones scrolled far enough.
    private func fill() {
        guard let inputs, visiblePart.height > 0 else { return }
        measureRows(near: visiblePart)
        let shownPart = visiblePart
        let keptPart = shownPart.insetBy(dx: 0, dy: -shownPart.height * Self.keptShareBeyondView)
        for (path, tile) in tiles where path != inputs.renaming?.path && (positions[path] == nil || !tile.frame.intersects(keptPart)) { takeAway(path) }
        let filledPart = shownPart.insetBy(dx: 0, dy: -shownPart.height * Self.filledShareBeyondView)
        for row in rows.rows(from: filledPart.minY, to: filledPart.maxY) {
            for position in columns.items(inRow: row, itemCount: inputs.items.count) { bringUp(inputs.items[position]) }
        }
        for (path, tile) in tiles {
            guard let position = positions[path] else { continue }
            // On whole pixels, so words and hairlines are sharp.
            let tileFrame = backingAlignedRect(frame(ofItemAt: position), options: .alignAllEdgesNearest)
            if tile.frame != tileFrame { tile.frame = tileFrame }
        }
    }

    /// AppKit asks for what lies beyond the view while nothing else is to be done. The rows just beyond it are filled already;
    /// screens further on would ask for pictures nobody may come to see.
    override func prepareContent(in rect: CGRect) {
        let filledPart = visiblePart.insetBy(dx: 0, dy: -visiblePart.height * Self.filledShareBeyondView), asked = rect.intersection(filledPart)
        super.prepareContent(in: asked.isNull ? visiblePart : asked)
    }

    private func bringUp(_ entry: VaultEntry) {
        if let tile = tiles[entry.path] { return tile.show(entry) }
        let tile = spareTiles.popLast() ?? MacLibraryTile(grid: self)
        tiles[entry.path] = tile
        if tile.superview == nil { addSubview(tile) }
        tile.isHidden = false
        tile.show(entry)
        inputs?.library.tileAppeared(entry)
    }

    private func takeAway(_ path: VaultPath) {
        guard let tile = tiles.removeValue(forKey: path) else { return }
        if let entry = tile.entry { inputs?.library.tileDisappeared(entry) }
        tile.empty()
        tile.isHidden = true
        spareTiles.append(tile)
    }

    /// A tile as high as its own content at its row's top.
    func frame(ofItemAt position: Int) -> CGRect {
        let row = position / columns.count, leading = columns.leading(ofColumn: position % columns.count)
        let leftEdge = inputs?.isRightToLeft == true ? bounds.width - leading - columns.width : leading
        return CGRect(x: leftEdge, y: rows.top(ofRow: row), width: columns.width,
                      height: rows.isMeasured(row) ? tileHeight(at: position) : rows.height(ofRow: row))
    }

    // MARK: Heights

    /// Measures the rows within a screen of `part`. Rows above it that turn out higher or lower than estimated move the scroll
    /// place with them, so what is read stays.
    private func measureRows(near part: CGRect) {
        guard rows.count > 0 else { return }
        let firstRow = min(rows.rows(from: part.minY, to: .greatestFiniteMagnitude).lowerBound, rows.count - 1), topBefore = rows.top(ofRow: firstRow)
        let columns = columns, itemCount = inputs?.items.count ?? 0
        let hasMeasured = rows.measure(rows.rows(from: part.minY - part.height, to: part.maxY + part.height)) { row in
            columns.items(inRow: row, itemCount: itemCount).map(tileHeight(at:)).max() ?? 0
        }
        guard hasMeasured else { return }
        fitHeight()
        let growthAbove = rows.top(ofRow: firstRow) - topBefore
        if abs(growthAbove) > 0.1 { scroll(toHeight: part.minY + growthAbove) }
    }

    private func tileHeight(at position: Int) -> CGFloat {
        guard let entry = entry(at: position), let metrics else { return 0 }
        if let height = tileHeights.known(for: entry.path, width: columns.width) { return height }
        let words = MacLibraryTileWords(of: entry, in: self, subtitle: "")
        let nameSize = metrics.nameSize(words.name, tileWidth: columns.width, accessoryWidth: words.accessoryWidth)
        let height = metrics.tileHeight(nameHeight: metrics.accessoryRise(of: words) + nameSize.height)
        tileHeights.remember(height, for: entry.path, name: words.name, accessoryWidth: words.accessoryWidth, width: columns.width)
        return height
    }

    /// A shown tile's name, dots or icon changed after it was measured, as when a folder's tags were read: its row is measured
    /// again.
    func tileWordsWereRead(of entry: VaultEntry, _ words: MacLibraryTileWords) {
        guard tileHeights.forget(entry.path, unlessNamed: words.name, accessoryWidth: words.accessoryWidth) else { return }
        needsMeasuring = true
        enclosingScrollView?.needsLayout = true
    }

    // MARK: The scroll place

    /// The tile at the top of the grid; nil at the folder's top.
    private var shownPlace: LibraryScrollPlace? {
        let shownTop = visiblePart.minY + (enclosingScrollView?.contentView.contentInsets.top ?? 0)
        guard shownTop > 0, rows.count > 0 else { return nil }
        let row = min(rows.rows(from: shownTop, to: .greatestFiniteMagnitude).lowerBound, rows.count - 1)
        guard row > 0 || shownTop > rows.top(ofRow: 0), let entry = entry(at: row * columns.count) else { return nil }
        return LibraryScrollPlace(topTile: entry.path, distanceBelowTileTop: shownTop - rows.top(ofRow: row))
    }

    /// The tile that stays at the top in another width: the one kept in the width before, unless the grid was scrolled since.
    private var placeToKeep: LibraryScrollPlace? {
        guard let kept = placeKeptWhileResized, abs(kept.height - visiblePart.minY) < 0.5 else { return shownPlace }
        return kept.place
    }

    /// Notes the place of the folder this grid was made for.
    private func rememberPlace() {
        guard let inputs, inputs.folder == ownFolder, placeToReturnTo == nil, visiblePart.height > 0 else { return }
        scrollPlaces?.remember(shownPlace, in: inputs.folder)
    }

    private func scroll(to place: LibraryScrollPlace) {
        guard let position = positions[place.topTile] else { return }
        let insets = enclosingScrollView?.contentView.contentInsets ?? NSEdgeInsetsZero
        scrollInSteps { rows.top(ofRow: position / columns.count) + place.distanceBelowTileTop - insets.top }
    }

    /// Scrolls just far enough to show the whole tile.
    private func reveal(_ path: VaultPath) {
        guard let position = positions[path] else { return }
        scrollInSteps { heightShowing(position) }
        fill()
    }

    /// The scroll height nearest to the one now at which the whole tile is seen.
    private func heightShowing(_ position: Int) -> CGFloat {
        let insets = enclosingScrollView?.contentView.contentInsets ?? NSEdgeInsetsZero
        let tileFrame = frame(ofItemAt: position), shownPart = visiblePart
        if tileFrame.minY < shownPart.minY + insets.top { return tileFrame.minY - insets.top }
        if tileFrame.maxY > shownPart.maxY - insets.bottom { return tileFrame.maxY + insets.bottom - shownPart.height }
        return shownPart.minY
    }

    /// Scrolls to a height that is an estimate until the rows around it are measured, which being there does.
    private func scrollInSteps(to height: () -> CGFloat) {
        for _ in 0..<Self.maximumStepsToFarTile {
            let insets = enclosingScrollView?.contentView.contentInsets ?? NSEdgeInsetsZero
            let furthest = max(frame.height + insets.bottom - visiblePart.height, -insets.top)
            let target = min(max(height(), -insets.top), furthest)
            guard abs(target - visiblePart.minY) > 0.5 else { break }
            scroll(toHeight: target)
            measureRows(near: visiblePart)
        }
    }

    private static let maximumStepsToFarTile = 4

    private func scroll(toHeight height: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        isMovingItself = true
        scrollView.contentView.setBoundsOrigin(CGPoint(x: scrollView.contentView.bounds.minX, y: height))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        isMovingItself = false
    }

    // MARK: Places in the grid

    /// The tile at a point of the grid, of a file that is listed.
    func tile(at point: CGPoint) -> MacLibraryTile? { tiles.values.first { tile in tile.frame.contains(point) } }

    /// A place of the scroll view, counted from its top left corner, in the grid.
    func point(atShownPlace place: CGPoint) -> CGPoint { CGPoint(x: place.x + visiblePart.minX, y: place.y + visiblePart.minY) }

    func customizeFolder(_ entry: VaultEntry) {
        guard let tile = tiles[entry.path] else { return }
        inputs?.actions.customizeFolder(entry, tile.frame.offsetBy(dx: -visiblePart.minX, dy: -visiblePart.minY))
    }

    // MARK: Accessibility

    /// The tiles in the order of the folder; reused, the views themselves are in none.
    override func accessibilityChildren() -> [Any]? {
        tiles.compactMap { path, tile in positions[path].map { position in (position, tile) } }.sorted { first, second in first.0 < second.0 }.map(\.1)
    }
}
#endif
