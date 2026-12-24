import SwiftUI

extension StructuredText {
  /// A layout description for a rendered table.
  ///
  /// `StructuredText` computes a `TableLayout` from the measured sizes of each cell and provides
  /// it to ``StructuredText/TableStyle`` when rendering table backgrounds and overlays. Styles
  /// can use it to draw dividers or row backgrounds that align with the table grid.
  public struct TableLayout: Hashable {
    private struct Row: Hashable {
      var minY: CGFloat
      var height: CGFloat
    }

    private struct Column: Hashable {
      var minX: CGFloat
      var width: CGFloat
    }

    /// The bounding rectangle that contains the whole table.
    public let bounds: CGRect

    /// The valid row indices for this table.
    public var rowIndices: Range<Int> { rows.indices }

    /// The valid column indices for this table.
    public var columnIndices: Range<Int> { columns.indices }

    /// The number of rows in the table.
    public var numberOfRows: Int { rows.count }

    /// The number of columns in the table.
    public var numberOfColumns: Int { columns.count }

    /// Graphite patch 64: whether the table begins with its rightmost column, as one in Arabic or Hebrew does.
    public var runsRightToLeft: Bool { columns.count > 1 && columns[0].minX > columns[1].minX }

    private let rows: [Row]
    private let columns: [Column]

    /// Graphite patch 67: the rows drawn now. All of them, but in a big table only those around its visible part: a
    /// style that draws something for each row draws it for these.
    public let drawnRowIndices: Range<Int>

    init(_ bounds: TableCell.Bounds, geometry: GeometryProxy) {
      if let wholeTable = bounds.wholeTable {
        self.init(wholeTable, in: geometry[wholeTable.bounds])
      } else {
        self.init(bounds.cells.mapValues { geometry[$0] })
      }
    }

    /// Graphite patch 67: the layout of a table that makes its rows on demand, which lies in `bounds`.
    private init(_ table: TableCell.Bounds.WholeTable, in bounds: CGRect) {
      self.bounds = bounds
      let places = table.texts.places
      let scale = max(table.displayScale, 1)
      func onPixel(_ position: CGFloat) -> CGFloat { (position * scale).rounded() / scale }
      rows = zip(places.rowMinY, places.rowHeights).map { rowMinY, height in
        let minY = onPixel(bounds.minY + rowMinY)
        return Row(minY: minY, height: onPixel(bounds.minY + rowMinY + height) - minY)
      }
      columns = zip(places.columnMinX, places.columnWidths).map { columnMinX, width in
        let minX = table.runsRightToLeft ? bounds.maxX - columnMinX - width : bounds.minX + columnMinX
        return Column(minX: onPixel(minX), width: onPixel(minX + width) - onPixel(minX))
      }
      drawnRowIndices = table.drawnRows.clamped(to: rows.indices)
    }

    init(_ cellBounds: [TableCell.Identifier: CGRect] = [:]) {
      let rowCount = Set(cellBounds.keys.map(\.row)).count
      let columnCount = Set(cellBounds.keys.map(\.column)).count

      var rows = Array(
        repeating: Row(minY: .greatestFiniteMagnitude, height: 0),
        count: rowCount
      )
      var columns = Array(
        repeating: Column(minX: .greatestFiniteMagnitude, width: 0),
        count: columnCount
      )

      for (identifier, bounds) in cellBounds {
        let row = identifier.row
        let column = identifier.column

        rows[row].minY = min(rows[row].minY, bounds.minY)
        rows[row].height = max(rows[row].height, bounds.height)

        columns[column].minX = min(columns[column].minX, bounds.minX)
        columns[column].width = max(columns[column].width, bounds.width)
      }

      self.rows = rows
      self.columns = columns
      drawnRowIndices = rows.indices
      self.bounds = cellBounds.values.reduce(CGRect.null, CGRectUnion)
    }

    /// Returns the bounds of the cell at the given row and column.
    public func cellBounds(row: Int, column: Int) -> CGRect {
      CGRect(
        origin: .init(x: columns[column].minX, y: rows[row].minY),
        size: CGSize(width: columns[column].width, height: rows[row].height)
      )
    }

    /// Returns the bounds of the given row.
    public func rowBounds(_ row: Int) -> CGRect {
      // Graphite patch 67: told from the first and the last column, as a big table is asked for each of its rows.
      guard let lastColumn = columnIndices.last else { return .null }
      return cellBounds(row: row, column: 0).union(cellBounds(row: row, column: lastColumn))
    }

    /// Returns the bounds of the given column.
    public func columnBounds(_ column: Int) -> CGRect {
      guard let lastRow = rowIndices.last else { return .null }
      return cellBounds(row: 0, column: column).union(cellBounds(row: lastRow, column: column))
    }

    /// Returns rectangles representing vertical dividers between columns.
    public func verticalDividers() -> [CGRect] {
      guard columns.count > 1 else { return [] }

      var dividers: [CGRect] = []

      // Graphite patch 64: the first column of a table that runs from right to left is the rightmost.
      for column in columnIndices.dropLast() {
        let (left, right) = runsRightToLeft ? (column + 1, column) : (column, column + 1)
        let leftMaxX = columns[left].minX + columns[left].width
        let rightMinX = columns[right].minX

        let width = rightMinX - leftMaxX
        guard width > 0 else { continue }

        dividers.append(
          CGRect(
            x: leftMaxX,
            y: bounds.minY,
            width: width,
            height: bounds.height
          )
        )
      }

      return dividers
    }

    /// Returns rectangles representing horizontal dividers between rows.
    public func horizontalDividers() -> [CGRect] {
      horizontalDividers(below: rowIndices)
    }

    /// Graphite patch 67: the dividers below the rows `rowsAbove`, for a big table, whose rows are drawn a few at a time.
    public func horizontalDividers(below rowsAbove: Range<Int>) -> [CGRect] {
      guard rows.count > 1 else { return [] }

      var dividers: [CGRect] = []

      for row in rowsAbove.clamped(to: rowIndices.dropLast().indices) {
        let topMaxY = rows[row].minY + rows[row].height
        let bottomMinY = rows[row + 1].minY

        let height = bottomMinY - topMaxY
        guard height > 0 else { continue }

        dividers.append(
          CGRect(
            x: bounds.minX,
            y: topMaxY,
            width: bounds.width,
            height: height
          )
        )
      }

      return dividers
    }

    /// Returns rectangles for all dividers in the table.
    public func dividers() -> [CGRect] {
      horizontalDividers() + verticalDividers()
    }
  }
}
