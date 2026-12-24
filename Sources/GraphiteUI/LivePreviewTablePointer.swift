/**
 * File: LivePreviewTablePointer.swift
 * -----------------------------------
 * Layer: UI
 * Description: A Live Preview table following the pointer: its "+" strips while the pointer is over it or near a strip,
 *              the grips of the cell under it and the buttons of a picture under it, and where its cells are.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import CoreGraphics

/// The pointer over a table, told by the block's own view: `RenderedBlockHostingView` on the Mac, where SwiftUI's hover does
/// not reach the table's layer under the text selection's AppKit view (HUNT-389), and `RenderedBlockPointerFollower` on the
/// iPad, where a hover on that layer took the taps of a cell's player (HUNT-445).
extension LivePreviewTableEditor {
    /// How far outside the table the pointer still counts as over it, so moving onto a "+" strip keeps it shown.
    static var pointerReachOutsideTable: CGFloat { TableAddStripsGeometry.thickness + TableAddStripsGeometry.gap }

    /// The pointer moved to `pointInBlock`, in the block's top-down coordinates, or left the block (nil): the strips show
    /// while it is over the table or near enough to reach a strip, the cell under it shows its grips (kept as the pointer
    /// moves off the table onto a grip), and a picture under it its buttons.
    func pointerMoved(toPointInBlock pointInBlock: CGPoint?) {
        guard let pointInBlock, let layout else {
            if isPointerOverTable { isPointerOverTable = false }
            if hoveredPicture != nil { hoveredPicture = nil }
            return
        }
        let point = CGPoint(x: pointInBlock.x - tableOriginInBlock.x, y: pointInBlock.y - tableOriginInBlock.y)
        let reach = Self.pointerReachOutsideTable
        let isOver = layout.bounds.insetBy(dx: -reach, dy: -reach).contains(point)
        if isOver != isPointerOverTable { isPointerOverTable = isOver }
        if layout.bounds.contains(point), let cell = Self.cell(at: point, in: layout), cell != hoveredCell { hoveredCell = cell }
        let picture = pictureFrames.last { picture in picture.frame.contains(pointInBlock) }
        if picture != hoveredPicture { hoveredPicture = picture }
    }

    /// The cursor at `pointInBlock`: the open hand over a grip shown there, which a drag moves (`LivePreviewTableGrips`);
    /// nil elsewhere, where the text's own cursor applies. The block's AppKit view sets it, as SwiftUI's own pointer
    /// style does not reach the grips under the text selection's view (HUNT-389).
    func dragCursor(atPointInBlock pointInBlock: CGPoint) -> DragCursor? {
        guard let layout, isPointerOverTable else { return nil }
        let point = CGPoint(x: pointInBlock.x - tableOriginInBlock.x, y: pointInBlock.y - tableOriginInBlock.y)
        let geometry = TableGripsGeometry(layout: layout, placement: tablePlacement)
        let isOverGrip = [hoveredCell, editingCell].compactMap { $0 }.contains { cell in
            (cell.column < layout.numberOfColumns && geometry.columnGrip(for: layout.columnBounds(cell.column)).contains(point))
                || (cell.row < layout.numberOfRows && geometry.rowGrip(for: layout.rowBounds(cell.row)).contains(point))
        }
        return isOverGrip ? .openHand : nil
    }
}

extension LivePreviewTableEditor {
    // MARK: Geometry

    /// The cell whose row and column contain `point`, in the table's coordinates; a point in
    /// the gap between cells goes to the nearer one, and one past an edge to the edge cell.
    static func cell(at point: CGPoint, in layout: TableCellGrid) -> TableCellPosition? {
        guard layout.numberOfRows > 0, layout.numberOfColumns > 0 else { return nil }
        let row = layout.rowIndices.last { row in
            row == 0 || point.y >= (layout.rowBounds(row - 1).maxY + layout.rowBounds(row).minY) / 2
        } ?? 0
        let column = layout.columnIndices.last { column in
            guard column > 0 else { return true }
            let (previousBounds, bounds) = (layout.columnBounds(column - 1), layout.columnBounds(column))
            return layout.runsRightToLeft ? point.x <= (previousBounds.minX + bounds.maxX) / 2 : point.x >= (previousBounds.maxX + bounds.minX) / 2
        } ?? 0
        return TableCellPosition(row: row, column: column)
    }

    /// Where the edited cell is drawn, or, for a row not laid out yet, below the last row.
    func frame(of cell: TableCellPosition, in layout: TableCellGrid) -> CGRect? {
        if cell.row < layout.numberOfRows, cell.column < layout.numberOfColumns {
            return layout.cellBounds(row: cell.row, column: cell.column)
        }
        guard let lastEditingFrame else { return nil }
        guard cell.row >= layout.numberOfRows, layout.numberOfRows > 0, cell.column < layout.numberOfColumns else { return lastEditingFrame }
        let columnBounds = layout.cellBounds(row: layout.numberOfRows - 1, column: cell.column)
        return CGRect(x: columnBounds.minX, y: columnBounds.maxY, width: columnBounds.width, height: columnBounds.height)
    }
}
