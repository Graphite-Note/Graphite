/**
 * File: LibraryGridController.swift
 * ---------------------------------
 * Layer: UI
 * Description: Fills the cells of the library's grid on the iPad and the iPhone and answers what is done to them: opening
 *              and choosing tiles, telling the library which tiles are on screen, and bringing a tile into view.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

/// The grid of one folder. The listing is a diffable data source keyed by path, so a file that comes or goes leaves the
/// cells of the others in place, and what is read of the library in a cell is followed by UIKit (`updateProperties`).
@MainActor
final class LibraryGridController: NSObject {
    private(set) var inputs: LibraryGridInputs?
    /// The tiles' sizes at the text size shown; nil before the first update.
    private(set) var metrics: LibraryGridTileMetrics?
    private(set) var accentColor = UIColor.tintColor
    private var resolvedAccentColor: Color.Resolved?
    let folderPictures = LibraryFolderPictures()

    private(set) var collectionView: LibraryGridCollectionView?
    private let layout = LibraryGridLayout()
    private var dataSource: UICollectionViewDiffableDataSource<Int, VaultPath>?
    private var tileHeights = LibraryGridTileHeights()
    private(set) lazy var dropping = LibraryGridDropping(grid: self)
    /// The cells whose tile the library was told is on screen.
    private var displayedCells: Set<LibraryGridCell> = []
    /// The places of the vault's folders, as the grid found them: another vault's library has others by the time this one leaves.
    private var scrollPlaces: LibraryScrollPlaces?
    /// Where the folder was left, held until the grid is scrolled from there: a grid that gets its width, or its columns
    /// beside a fold, in steps as the library comes back still ends at the tile.
    private var place: LibraryScrollPlace?
    /// The columns and the scroll offset `place` was last brought up in; nil before the first time.
    private var broughtUp: (columns: LibraryGridColumns, offset: CGFloat)?

    // MARK: The view

    func makeCollectionView() -> UICollectionView {
        let collectionView = LibraryGridCollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.willLayOut = { [weak self] in self?.returnToPlace() }
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        // The safe area's sides too, as the content of SwiftUI's scroll view has them.
        collectionView.contentInsetAdjustmentBehavior = .always
        // Without Full Keyboard Access the arrow keys scroll, as in SwiftUI's scroll view; with it, the tiles are elements.
        collectionView.allowsFocus = false
        collectionView.dragInteractionEnabled = true
        let registration = UICollectionView.CellRegistration<LibraryGridCell, VaultPath> { [weak self] cell, indexPath, _ in
            guard let self, let entry = entry(at: indexPath) else { return }
            cell.show(entry, in: self)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, path in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: path)
        }
        layout.tileHeight = { [weak self] position, width in self?.tileHeight(at: position, width: width) ?? 0 }
        layout.knownTileHeight = { [weak self] position, width in
            guard let self, let entry = entry(at: IndexPath(item: position, section: 0)) else { return nil }
            return tileHeights.known(for: entry.path, width: width)
        }
        collectionView.delegate = self
        collectionView.dragDelegate = self
        collectionView.addInteraction(UIDropInteraction(delegate: dropping))
        self.collectionView = collectionView
        return collectionView
    }

    /// The grid leaves the window: its tiles are no longer on screen.
    func endShowing() {
        if let inputs { scrollPlaces?.remember(shownPlace, in: inputs.folder) }
        for cell in displayedCells { tellDisappeared(cell) }
        displayedCells = []
    }

    // MARK: What is shown

    func show(_ newInputs: LibraryGridInputs, sizing: LibraryGridTileSizing, accentColor newAccentColor: Color.Resolved) {
        let previousInputs = inputs
        inputs = newInputs
        if newAccentColor != resolvedAccentColor {
            resolvedAccentColor = newAccentColor
            accentColor = UIColor(Color(newAccentColor))
        }
        if metrics?.sizing != sizing {
            let newMetrics = LibraryGridTileMetrics(sizing: sizing)
            metrics = newMetrics
            tileHeights.forgetAll()
            layout.estimatedTileHeight = newMetrics.singleLineTileHeight
            layout.measureAgain()
        }
        let startsAtTheRight = newInputs.isRightToLeft || newInputs.vaultSide == .rightToLeft
        newInputs.library.drawNotePages(for: LibraryNotePageAppearance(pixelHeight: Int((sizing.artworkHeight * sizing.displayScale).rounded()),
                                                                       accentColor: newAccentColor, isRightToLeft: startsAtTheRight))
        layout.minimumTileWidth = newInputs.minimumTileWidth
        layout.columnsBesideFold = newInputs.columnsBesideFold
        layout.isRightToLeft = newInputs.isRightToLeft
        list(newInputs.items, after: previousInputs?.items)
        updateShownCells()
        if let focusPath = newInputs.selection.focusPath, focusPath != previousInputs?.selection.focusPath { reveal(focusPath) }
    }

    /// Lists the folder's items: all at once the first time, then only what came, went or moved, which travels there.
    private func list(_ items: [VaultEntry], after previousItems: [VaultEntry]?) {
        guard let dataSource else { return }
        let paths = items.map(\.path)
        guard let previousItems else {
            scrollPlaces = inputs?.library.scrollPlaces
            place = inputs.flatMap { inputs in scrollPlaces?.place(in: inputs.folder) }
            dataSource.applySnapshotUsingReloadData(Self.snapshot(of: paths))
            return
        }
        // Another version of a listed file changes no place: its cell is told below.
        guard items != previousItems, paths != previousItems.map(\.path) else { return }
        let animates = !GraphiteMotion.isReduced && collectionView?.window != nil
            && LibraryGridMotion.animates(from: previousItems.count, to: items.count)
        if animates, let collectionView {
            // Where the tiles that go stand now, for them to shrink away from there.
            layout.leavingFrames = Dictionary(uniqueKeysWithValues: collectionView.indexPathsForVisibleItems.compactMap { indexPath in
                collectionView.cellForItem(at: indexPath).map { cell in (indexPath, cell.frame) }
            })
        }
        // Another order puts other tiles in a row, also where their number is the same.
        layout.measureAgain()
        dataSource.apply(Self.snapshot(of: paths), animatingDifferences: animates)
    }

    private static func snapshot(of paths: [VaultPath]) -> NSDiffableDataSourceSnapshot<Int, VaultPath> {
        var snapshot = NSDiffableDataSourceSnapshot<Int, VaultPath>()
        snapshot.appendSections([0])
        snapshot.appendItems(paths)
        return snapshot
    }

    private func updateShownCells() {
        guard let collectionView else { return }
        for case let cell as LibraryGridCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell), let entry = entry(at: indexPath) else { continue }
            cell.show(entry, in: self)
        }
    }

    func entry(at indexPath: IndexPath) -> VaultEntry? {
        guard let items = inputs?.items, items.indices.contains(indexPath.item) else { return nil }
        return items[indexPath.item]
    }

    func cell(at indexPath: IndexPath) -> LibraryGridCell? { collectionView?.cellForItem(at: indexPath) as? LibraryGridCell }

    func content(of entry: VaultEntry) -> LibraryGridTileContent {
        content(of: entry, subtitle: inputs.map { inputs in LibraryTileWording.subtitle(of: entry, in: inputs.library, sortOrder: inputs.sortOrder) } ?? "")
    }

    private func content(of entry: VaultEntry, subtitle: String) -> LibraryGridTileContent {
        guard let inputs else {
            return LibraryGridTileContent(name: entry.path.name, subtitle: subtitle, isBookmarked: false, tagColors: [], noteIcon: nil, selection: .notSelecting)
        }
        let tagColors = entry.isDirectory ? Array(inputs.library.folderLooks.tagColors(of: entry.path).prefix(LibraryGridTileMetrics.maximumTagDots)) : []
        return LibraryGridTileContent(name: inputs.entries.displayName(entry.path), subtitle: subtitle,
                                      isBookmarked: inputs.entries.isBookmarked(entry.path), tagColors: tagColors,
                                      noteIcon: entry.isDirectory ? nil : inputs.noteIcons?.icon(of: entry.path), selection: selection(of: entry))
    }

    func selection(of entry: VaultEntry) -> LibraryTileSelection {
        inputs.map { inputs in LibraryTileSelection(of: entry.path, in: inputs.selection) } ?? .notSelecting
    }

    // MARK: Heights

    private func tileHeight(at position: Int, width: CGFloat) -> CGFloat {
        guard let entry = entry(at: IndexPath(item: position, section: 0)), let metrics else { return 0 }
        if let height = tileHeights.known(for: entry.path, width: width) { return height }
        // The subtitle has one line whatever it says; read here, a folder counted would lay out the whole grid.
        let content = content(of: entry, subtitle: "")
        let nameHeight = metrics.nameSize(content.name, tileWidth: width, accessoryWidth: content.accessoryWidth).height
        let height = metrics.tileHeight(nameHeight: nameHeight)
        tileHeights.remember(height, for: entry.path, name: content.name, accessoryWidth: content.accessoryWidth, width: width)
        return height
    }

    /// A shown tile's name, dots or icon changed after it was measured, as when a folder's tags were read: its row is
    /// measured again.
    func tileContentWasRead(of entry: VaultEntry, _ content: LibraryGridTileContent) {
        guard tileHeights.forget(entry.path, unlessNamed: content.name, accessoryWidth: content.accessoryWidth) else { return }
        layout.measureAgain()
    }

    // MARK: The place the folder was left at

    /// The tile at the top of the grid; nil at the folder's top. A grid that was never laid out leaves the place as it found it.
    private var shownPlace: LibraryScrollPlace? {
        if broughtUp == nil, let place { return place }
        guard let collectionView, collectionView.bounds.height > 0 else { return nil }
        let shownTop = collectionView.bounds.minY + collectionView.adjustedContentInset.top
        guard shownTop > 0, let position = layout.firstItem(below: shownTop), let entry = entry(at: IndexPath(item: position, section: 0)) else { return nil }
        return LibraryScrollPlace(topTile: entry.path, distanceBelowTileTop: shownTop - layout.frame(ofItemAt: position).minY)
    }

    /// Scrolls to `place` before the grid is laid out, so no tile of the folder's top is made first.
    private func returnToPlace() {
        guard let place, let collectionView, collectionView.window != nil, !collectionView.bounds.isEmpty else { return }
        if let broughtUp, abs(broughtUp.offset - collectionView.contentOffset.y) > 1 { return self.place = nil }
        layout.prepare()
        guard layout.columns != broughtUp?.columns else { return }
        guard let position = inputs?.items.firstIndex(where: { entry in entry.path == place.topTile }) else { return self.place = nil }
        let insets = collectionView.adjustedContentInset
        // The rows above are estimated until a screen of them is measured, which being there does.
        for _ in 0..<Self.maximumStepsToFarTile {
            let furthestOffset = max(layout.collectionViewContentSize.height + insets.bottom - collectionView.bounds.height, -insets.top)
            let offset = min(max(layout.frame(ofItemAt: position).minY + place.distanceBelowTileTop - insets.top, -insets.top), furthestOffset)
            guard abs(offset - collectionView.contentOffset.y) > 0.5 else { break }
            collectionView.contentOffset.y = offset
            layout.prepare()
        }
        broughtUp = (layout.columns, collectionView.contentOffset.y)
    }

    // MARK: Opening, choosing, revealing

    /// A tap or VoiceOver's press: chooses the tile while several are chosen, opens it otherwise.
    func activate(_ entry: VaultEntry) {
        guard let inputs else { return }
        if inputs.selection.isSelecting { return inputs.actions.toggleChoice(entry) }
        if !entry.isDirectory, let indexPath = dataSource?.indexPath(for: entry.path), let artwork = cell(at: indexPath)?.artworkView {
            inputs.library.openingTileFrame = artwork.convert(artwork.bounds, to: nil)
        }
        inputs.actions.open(entry)
    }

    /// Scrolls just far enough to show the whole tile.
    private func reveal(_ path: VaultPath) {
        place = nil
        guard let collectionView, let indexPath = dataSource?.indexPath(for: path) else { return }
        collectionView.layoutIfNeeded()
        let tileFrame = layout.frame(ofItemAt: indexPath.item), shownBounds = collectionView.bounds
        // The rows within a screen are measured, so the tile's place is known.
        if shownBounds.insetBy(dx: 0, dy: -shownBounds.height).intersects(tileFrame) {
            return collectionView.scrollRectToVisible(tileFrame, animated: !GraphiteMotion.isReduced)
        }
        // Further away it is an estimate until the rows around it are measured, which showing them does.
        for _ in 0..<Self.maximumStepsToFarTile {
            collectionView.scrollRectToVisible(layout.frame(ofItemAt: indexPath.item), animated: false)
            collectionView.layoutIfNeeded()
            let shownArea = collectionView.bounds.inset(by: collectionView.adjustedContentInset), revealedFrame = layout.frame(ofItemAt: indexPath.item)
            if shownArea.minY <= revealedFrame.minY, revealedFrame.maxY <= shownArea.maxY { return }
        }
    }

    private static let maximumStepsToFarTile = 4

    func customizeFolder(_ entry: VaultEntry, over cell: LibraryGridCell) {
        guard let collectionView else { return }
        let tileFrame = cell.convert(cell.bounds, to: collectionView).offsetBy(dx: -collectionView.bounds.minX, dy: -collectionView.bounds.minY)
        inputs?.actions.customizeFolder(entry, tileFrame)
    }

    // MARK: Accessibility

    func spokenLabel(of entry: VaultEntry) -> String? {
        inputs.map { inputs in
            LibraryTileWording.spokenLabel(of: entry, displayName: inputs.entries.displayName(entry.path), in: inputs.library, sortOrder: inputs.sortOrder)
        }
    }

    /// The menu's actions as VoiceOver's custom actions, made when it asks for them.
    func accessibilityActions(of entry: VaultEntry, in cell: LibraryGridCell) -> [UIAccessibilityCustomAction] {
        guard let inputs, !inputs.selection.isSelecting else { return [] }
        var actions = inputs.entries.accessibilityActions(entry).map { entryAction in
            UIAccessibilityCustomAction(name: entryAction.title) { _ in
                entryAction.perform()
                return true
            }
        }
        if entry.isDirectory {
            actions.append(UIAccessibilityCustomAction(name: "Customize Folder") { [weak self, weak cell] _ in
                guard let self, let cell else { return false }
                customizeFolder(entry, over: cell)
                return true
            })
        }
        return actions
    }
}

// MARK: Collection view delegate

extension LibraryGridController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // What is chosen is the library's to say; the collection view keeps no choice of its own.
        collectionView.deselectItem(at: indexPath, animated: false)
        if let entry = entry(at: indexPath) { activate(entry) }
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let cell = cell as? LibraryGridCell, let entry = entry(at: indexPath), let library = inputs?.library else { return }
        // The new tile first: the library lets go of a file's picture when its last tile leaves.
        library.tileAppeared(entry)
        tellDisappeared(cell)
        cell.displayedEntry = entry
        displayedCells.insert(cell)
        // UIKit may bring back a cell it kept just off the screen without asking for it again: what changed meanwhile, as the
        // choice, is shown with the tile, without the animation of a change seen.
        cell.show(entry, in: self, isAnimated: false)
        dropping.markTarget(in: cell, at: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let cell = cell as? LibraryGridCell else { return }
        tellDisappeared(cell)
        displayedCells.remove(cell)
    }

    private func tellDisappeared(_ cell: LibraryGridCell) {
        guard let entry = cell.displayedEntry else { return }
        cell.displayedEntry = nil
        inputs?.library.tileDisappeared(entry)
    }
}

/// The grid's collection view, which says when it is about to be laid out.
final class LibraryGridCollectionView: UICollectionView {
    var willLayOut: () -> Void = {}

    override func layoutSubviews() {
        willLayOut()
        super.layoutSubviews()
    }
}

/// The heights of the tiles measured so far, by file, in columns of one width.
struct LibraryGridTileHeights {
    private struct Measurement {
        let height: CGFloat
        /// What the height was measured from.
        let name: String
        let accessoryWidth: CGFloat
    }

    private var width: CGFloat = 0
    private var measurements: [VaultPath: Measurement] = [:]

    func known(for path: VaultPath, width: CGFloat) -> CGFloat? {
        width == self.width && !measurements.isEmpty ? measurements[path]?.height : nil
    }

    mutating func remember(_ height: CGFloat, for path: VaultPath, name: String, accessoryWidth: CGFloat, width: CGFloat) {
        if width != self.width {
            self.width = width
            measurements = [:]
        }
        measurements[path] = Measurement(height: height, name: name, accessoryWidth: accessoryWidth)
    }

    /// Forgets a tile measured with another name or accessory; whether there was one.
    mutating func forget(_ path: VaultPath, unlessNamed name: String, accessoryWidth: CGFloat) -> Bool {
        guard let measurement = measurements[path], measurement.name != name || measurement.accessoryWidth != accessoryWidth else { return false }
        measurements[path] = nil
        return true
    }

    mutating func forgetAll() { measurements = [:] }
}
#endif
