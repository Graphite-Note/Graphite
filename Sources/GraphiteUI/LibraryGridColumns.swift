/**
 * File: LibraryGridColumns.swift
 * ------------------------------
 * Layer: UI
 * Description: Where the columns and the rows of the library's grid lie, as SwiftUI's adaptive grid lays them out: how many
 *              columns fit, how wide they are, and the place of a row whose height is known or still estimated.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import CoreGraphics
import GraphiteCore

/// The columns of the grid in a width.
struct LibraryGridColumns: Equatable {
    /// Between the grid's edges and its tiles.
    static let paddingPoints: CGFloat = 20
    /// Between two columns.
    static let spacingPoints: CGFloat = 20
    /// Between two rows.
    static let rowSpacingPoints: CGFloat = 28
    /// A column grows to this share of its least width before another one fits.
    static let maximumWidthShare: CGFloat = 1.3

    let width: CGFloat
    /// Each column's left edge.
    private let leadings: [CGFloat]

    var count: Int { leadings.count }

    /// As many columns as tiles fit, in the middle of the grid; the columns `besideFold` when a display's fold runs down it.
    init(gridWidth: CGFloat, minimumTileWidth: CGFloat, besideFold foldedColumns: [FoldedGridColumn]?) {
        if let foldedColumns, let firstColumn = foldedColumns.first {
            width = firstColumn.widthPoints
            var leading = Self.paddingPoints
            leadings = foldedColumns.map { column in
                defer { leading += column.widthPoints + column.spacingAfterPoints }
                return leading
            }
            return
        }
        let fittingCount = max(LibraryGridMove.columnCount(width: gridWidth, padding: Self.paddingPoints, minimumColumnWidth: minimumTileWidth,
                                                           spacing: Self.spacingPoints), 1)
        let availableWidth = max(gridWidth - 2 * Self.paddingPoints, 0)
        let columnsWidth = availableWidth - Self.spacingPoints * CGFloat(fittingCount - 1)
        let columnWidth = min(max(columnsWidth / CGFloat(fittingCount), minimumTileWidth), minimumTileWidth * Self.maximumWidthShare)
        let tilesWidth = columnWidth * CGFloat(fittingCount) + Self.spacingPoints * CGFloat(fittingCount - 1)
        let firstLeading = Self.paddingPoints + (availableWidth - tilesWidth) / 2
        width = columnWidth
        leadings = (0..<fittingCount).map { column in firstLeading + CGFloat(column) * (columnWidth + Self.spacingPoints) }
    }

    /// The columns on either side of a fold among `divisions`, as many as fit on each half; nil when none runs down the grid.
    static func besideFold(in divisions: [CGRect], gridWidth: CGFloat, minimumTileWidth: CGFloat) -> [FoldedGridColumn]? {
        DisplayFoldLayout.gridColumns(besidesFoldIn: divisions, viewWidthPoints: gridWidth, paddingPoints: paddingPoints,
                                      columnWidthPoints: minimumTileWidth...(minimumTileWidth * maximumWidthShare), spacingPoints: spacingPoints)
    }

    func leading(ofColumn column: Int) -> CGFloat { leadings[column] }

    func rowCount(itemCount: Int) -> Int { (itemCount + count - 1) / count }

    func items(inRow row: Int, itemCount: Int) -> Range<Int> { row * count ..< min((row + 1) * count, itemCount) }
}

/// The rows of the grid, each as high as its highest tile. A row's height is known once its tiles were measured, which is
/// done shortly before it scrolls on screen; until then it counts as `estimatedHeight`, so opening a folder of 10,000 files
/// measures one screen of names and not all of them.
struct LibraryGridRows: Equatable {
    let estimatedHeight: CGFloat
    /// The measured heights, nil for a row not measured yet.
    private var heights: [CGFloat?]
    /// Each row's top, and after the last one where another would start.
    private var tops: [CGFloat] = []

    init(rowCount: Int, estimatedHeight: CGFloat) {
        self.estimatedHeight = estimatedHeight
        heights = Array(repeating: nil, count: rowCount)
        placeRows(from: 0)
    }

    var count: Int { heights.count }

    /// The grid's height with its padding.
    var contentHeight: CGFloat {
        guard count > 0 else { return 0 }
        return tops[count] - LibraryGridColumns.rowSpacingPoints + LibraryGridColumns.paddingPoints
    }

    func top(ofRow row: Int) -> CGFloat { tops[row] }
    func height(ofRow row: Int) -> CGFloat { heights[row] ?? estimatedHeight }
    func isMeasured(_ row: Int) -> Bool { heights[row] != nil }

    /// The rows any part of which lies between two heights of the grid.
    func rows(from upperEdge: CGFloat, to lowerEdge: CGFloat) -> Range<Int> {
        guard count > 0, lowerEdge > upperEdge else { return 0..<0 }
        // The first row whose space, up to the next row's top, reaches below the upper edge.
        let first = min(firstRow { row in tops[row + 1] - LibraryGridColumns.rowSpacingPoints > upperEdge }, count)
        let end = firstRow { row in tops[row] >= lowerEdge }
        return first..<max(first, min(end, count))
    }

    /// Measures the rows of `range` not measured yet; whether any row's height was unknown.
    mutating func measure(_ range: Range<Int>, height: (Int) -> CGFloat) -> Bool {
        let unmeasuredRows = range.clamped(to: 0..<count).filter { row in heights[row] == nil }
        guard let firstRow = unmeasuredRows.first else { return false }
        for row in unmeasuredRows { heights[row] = height(row) }
        placeRows(from: firstRow)
        return true
    }

    /// Takes heights measured before, one a row, nil where none is known.
    mutating func restore(_ knownHeights: [CGFloat?]) {
        guard knownHeights.count == heights.count, knownHeights.contains(where: { height in height != nil }) else { return }
        heights = knownHeights
        placeRows(from: 0)
    }

    func hasUnmeasuredRow(in range: Range<Int>) -> Bool {
        range.clamped(to: 0..<count).contains { row in heights[row] == nil }
    }

    private mutating func placeRows(from firstRow: Int) {
        if tops.isEmpty { tops = Array(repeating: LibraryGridColumns.paddingPoints, count: heights.count + 1) }
        for row in firstRow..<heights.count { tops[row + 1] = tops[row] + height(ofRow: row) + LibraryGridColumns.rowSpacingPoints }
    }

    /// The first row that `isReached`, by halving: rows are in order, so once one is reached all after it are.
    private func firstRow(_ isReached: (Int) -> Bool) -> Int {
        var lowerBound = 0, upperBound = count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if isReached(middle) { upperBound = middle } else { lowerBound = middle + 1 }
        }
        return lowerBound
    }
}
