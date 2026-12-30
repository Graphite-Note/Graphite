/**
 * File: LibraryGridLayout.swift
 * -----------------------------
 * Layer: UI
 * Description: Lays the library's collection view out on the iPad and the iPhone: tiles in columns, each row as high as its
 *              highest tile, its names measured shortly before the row scrolls on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

#if os(iOS)
import UIKit
import GraphiteCore

/// The collection view's layout. Only the rows within a screen of what is shown are measured (`LibraryGridRows`); a row
/// above the screen that turns out higher or lower than estimated moves the scroll place with it, so what is read stays.
final class LibraryGridLayout: UICollectionViewLayout {
    /// The height of the tile at a position, in a column's width.
    var tileHeight: (_ position: Int, _ width: CGFloat) -> CGFloat = { _, _ in 0 }
    /// The height of a tile measured before in a column of this width, nil for one that was not.
    var knownTileHeight: (_ position: Int, _ width: CGFloat) -> CGFloat? = { _, _ in nil }
    var minimumTileWidth: CGFloat = 140 { didSet { if minimumTileWidth != oldValue { measureAgain() } } }
    var columnsBesideFold: [FoldedGridColumn]? { didSet { if columnsBesideFold != oldValue { measureAgain() } } }
    /// Whether the first tile of a row is at its right.
    var isRightToLeft = false { didSet { if isRightToLeft != oldValue { invalidateLayout() } } }
    /// The height a row not measured yet counts as.
    var estimatedTileHeight: CGFloat = 200 { didSet { if estimatedTileHeight != oldValue { measureAgain() } } }

    private(set) var columns = LibraryGridColumns(gridWidth: 0, minimumTileWidth: 140, besideFold: nil)
    private(set) var rows = LibraryGridRows(rowCount: 0, estimatedHeight: 0)
    private var itemCount = 0
    private var needsMeasuring = true
    /// Where the tiles on screen stood before the listing changed.
    var leavingFrames: [IndexPath: CGRect] = [:]
    private var arrivingItems: Set<IndexPath> = []
    private var leavingItems: Set<IndexPath> = []
    /// The scale a tile that comes grows from, and one that goes shrinks to.
    private static let absentTileScale: CGFloat = 0.8

    /// Forgets every row's height, after the tiles, their names or the text size changed.
    func measureAgain() {
        needsMeasuring = true
        invalidateLayout()
    }

    // MARK: Layout

    /// Tiles that come, go or change places change what each row holds, however many tiles there are after it.
    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        if context.invalidateDataSourceCounts { needsMeasuring = true }
        super.invalidateLayout(with: context)
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let shownItemCount = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        let shownColumns = LibraryGridColumns(gridWidth: contentWidth(for: collectionView.bounds.width), minimumTileWidth: minimumTileWidth,
                                              besideFold: columnsBesideFold)
        if needsMeasuring || shownItemCount != itemCount || shownColumns != columns {
            needsMeasuring = false
            itemCount = shownItemCount
            columns = shownColumns
            rows = LibraryGridRows(rowCount: columns.rowCount(itemCount: itemCount), estimatedHeight: estimatedTileHeight)
            restoreKnownRows()
        }
        _ = measureRows(around: collectionView.bounds)
    }

    /// Gives the rows above and below the screen the heights measured before the listing changed, so a file that comes or goes
    /// leaves the scroll place where it was.
    private func restoreKnownRows() {
        let columns = columns, itemCount = itemCount
        let knownHeights = (0..<rows.count).map { row -> CGFloat? in
            var height: CGFloat = 0
            for position in columns.items(inRow: row, itemCount: itemCount) {
                guard let tileHeight = knownTileHeight(position, columns.width) else { return nil }
                height = max(height, tileHeight)
            }
            return height
        }
        rows.restore(knownHeights)
    }

    /// The width inside the safe area's sides, as the content of SwiftUI's scroll view has it.
    private func contentWidth(for viewWidth: CGFloat) -> CGFloat {
        guard let collectionView else { return viewWidth }
        return max(viewWidth - collectionView.adjustedContentInset.left - collectionView.adjustedContentInset.right, 0)
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: contentWidth(for: collectionView?.bounds.width ?? 0), height: rows.contentHeight)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        rows.rows(from: rect.minY, to: rect.maxY).flatMap { row in
            columns.items(inRow: row, itemCount: itemCount).map(attributes(ofItemAt:))
        }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.item < itemCount ? attributes(ofItemAt: indexPath.item) : nil
    }

    private func attributes(ofItemAt position: Int) -> UICollectionViewLayoutAttributes {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: position, section: 0))
        attributes.frame = frame(ofItemAt: position)
        return attributes
    }

    /// A tile as high as its own content at its row's top, as SwiftUI aligns the tiles of a row.
    func frame(ofItemAt position: Int) -> CGRect {
        let row = position / columns.count
        let leading = columns.leading(ofColumn: position % columns.count)
        return CGRect(x: isRightToLeft ? collectionViewContentSize.width - leading - columns.width : leading, y: rows.top(ofRow: row), width: columns.width,
                      height: rows.isMeasured(row) ? tileHeight(position, columns.width) : estimatedTileHeight)
    }

    /// The first tile of the first row that reaches below `height`; nil for an empty grid.
    func firstItem(below height: CGFloat) -> Int? {
        guard rows.count > 0 else { return nil }
        return min(rows.rows(from: height, to: .greatestFiniteMagnitude).lowerBound, rows.count - 1) * columns.count
    }

    // MARK: Tiles coming and going

    override func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updateItems)
        for update in updateItems {
            if update.updateAction == .insert, let indexPath = update.indexPathAfterUpdate { arrivingItems.insert(indexPath) }
            if update.updateAction == .delete, let indexPath = update.indexPathBeforeUpdate { leavingItems.insert(indexPath) }
        }
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        arrivingItems = []
        leavingItems = []
        leavingFrames = [:]
    }

    override func initialLayoutAttributesForAppearingItem(at itemIndexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard arrivingItems.contains(itemIndexPath), itemIndexPath.item < itemCount else {
            return super.initialLayoutAttributesForAppearingItem(at: itemIndexPath)
        }
        return absent(attributes(ofItemAt: itemIndexPath.item))
    }

    override func finalLayoutAttributesForDisappearingItem(at itemIndexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard leavingItems.contains(itemIndexPath), let frame = leavingFrames[itemIndexPath] else {
            return super.finalLayoutAttributesForDisappearingItem(at: itemIndexPath)
        }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: itemIndexPath)
        attributes.frame = frame
        return absent(attributes)
    }

    private func absent(_ attributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        attributes.alpha = 0
        attributes.transform = CGAffineTransform(scaleX: Self.absentTileScale, y: Self.absentTileScale)
        return attributes
    }

    // MARK: Measuring while scrolling

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        if contentWidth(for: newBounds.width) != collectionViewContentSize.width || columnsChange(for: newBounds) { return true }
        return rows.hasUnmeasuredRow(in: rows.rows(from: newBounds.minY - newBounds.height / 2, to: newBounds.maxY + newBounds.height / 2))
    }

    private func columnsChange(for bounds: CGRect) -> Bool {
        columns != LibraryGridColumns(gridWidth: contentWidth(for: bounds.width), minimumTileWidth: minimumTileWidth, besideFold: columnsBesideFold)
    }

    override func invalidationContext(forBoundsChange newBounds: CGRect) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        guard !columnsChange(for: newBounds) else { return context }
        let heightBefore = rows.contentHeight
        let growthAbove = measureRows(around: newBounds)
        context.contentOffsetAdjustment = CGPoint(x: 0, y: growthAbove)
        context.contentSizeAdjustment = CGSize(width: 0, height: rows.contentHeight - heightBefore)
        return context
    }

    /// Measures the rows within a screen of `visibleBounds`; how much the rows above its top grew by it.
    private func measureRows(around visibleBounds: CGRect) -> CGFloat {
        guard rows.count > 0, visibleBounds.height > 0 else { return 0 }
        let firstVisibleRow = min(rows.rows(from: visibleBounds.minY, to: .greatestFiniteMagnitude).lowerBound, rows.count - 1)
        let topBefore = rows.top(ofRow: firstVisibleRow)
        let nearbyRows = rows.rows(from: visibleBounds.minY - visibleBounds.height, to: visibleBounds.maxY + visibleBounds.height)
        let columns = columns, itemCount = itemCount, tileHeight = tileHeight
        let hasMeasured = rows.measure(nearbyRows) { row in
            columns.items(inRow: row, itemCount: itemCount).map { position in tileHeight(position, columns.width) }.max() ?? 0
        }
        return hasMeasured ? rows.top(ofRow: firstVisibleRow) - topBefore : 0
    }
}
#endif
