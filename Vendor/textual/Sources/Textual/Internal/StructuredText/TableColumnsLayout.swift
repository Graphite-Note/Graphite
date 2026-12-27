import SwiftUI

// MARK: - Overview
//
// Graphite patch: `TableColumnsLayout` arranges a table's cells in place of SwiftUI's `Grid`.
//
// `Grid` gives each column the width its widest cell asks for, and a `Text` asks for whatever
// it is offered, down to one letter per line. A table offered less width than its content
// therefore either kept its full width (when offered none, as inside a horizontal scroll view)
// or broke words apart. This layout sizes columns the way a web browser sizes a table:
//
// - A column is never wider than its widest cell on one line.
// - A column is never narrower than the widest word, formula, or smallest image in it.
// - A table offered a width between those two shares what is left among its columns, in
//   proportion to how much each can shrink.
//
// A table that cannot become as narrow as it is offered keeps the narrowest width it can take,
// and its container scrolls.
//
// The two limits of a cell are measured on hidden copies of it (`TableCellWidthProbe`) where
// the visible cell cannot report them: its text wraps to any width, and its images already
// have the size of the column they are in. A cell of one word or formula needs no copy.

extension StructuredText {
  /// What a subview of `TableColumnsLayout` is.
  enum TableColumnsLayoutRole: Hashable {
    /// The visible cell. Its width on one line is each limit that no probe measures.
    case cell(row: Int, column: Int)
    /// A hidden copy of the cell, as narrow as it can be without breaking a word. A cell that
    /// can wrap, or whose attachments fit the width they are offered, has one.
    case narrowestWidthProbe(row: Int, column: Int)
    /// A hidden copy of the cell on one line, with its images at their full size. A cell
    /// whose attachments fit the width they are offered has one.
    case widestWidthProbe(row: Int, column: Int)
  }

  struct TableColumnsLayoutRoleKey: LayoutValueKey {
    static let defaultValue: TableColumnsLayoutRole? = nil
  }

  struct TableColumnsLayout: Layout {
    /// The space between cells when the table style sets none.
    static let defaultCellSpacing: CGFloat = 8

    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    /// Graphite patch 70: tells how narrow the columns can be; nil for a table whose hidden copies tell it.
    var measuredNarrowestWidths: TableNarrowestWidths? = nil

    /// What the cells answered. SwiftUI asks a table for its size several times and then to place
    /// its cells, mostly for the same width; it makes a new cache when a cell changes.
    struct Cache {
      fileprivate var contents: Contents?
      /// The last arrangements made, the newest last.
      fileprivate var arrangements: [Arrangement] = []

      /// Room for the widths of one layout: none, the narrowest, and those offered.
      static let maximumArrangementCount = 4
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func sizeThatFits(
      proposal: ProposedViewSize,
      subviews: Subviews,
      cache: inout Cache
    ) -> CGSize {
      arrangement(proposedWidth: proposal.width, subviews: subviews, cache: &cache).size
    }

    func placeSubviews(
      in bounds: CGRect,
      proposal: ProposedViewSize,
      subviews: Subviews,
      cache: inout Cache
    ) {
      let arrangement = arrangement(
        proposedWidth: proposal.width, subviews: subviews, cache: &cache)

      for (subviewIndex, subview) in zip(subviews.indices, subviews) {
        guard case .cell(let row, let column) = cache.contents?.roles[subviewIndex],
          let cellHeight = arrangement.cellHeights[subviewIndex]
        else {
          // A probe is only measured. It is hidden, so where it lies does not matter.
          subview.place(at: bounds.origin, proposal: .unspecified)
          continue
        }

        // Cells are centered in their row, as `Grid` centers them.
        let rowHeight = arrangement.rowHeights[row]
        subview.place(
          at: CGPoint(
            x: bounds.minX + arrangement.columnMinX[column],
            y: bounds.minY + arrangement.rowMinY[row] + (rowHeight - cellHeight) / 2
          ),
          proposal: ProposedViewSize(width: arrangement.columnWidths[column], height: cellHeight)
        )
      }
    }

    /// The width of each column of a table that is offered `availableWidth` for its columns.
    ///
    /// - Parameters:
    ///   - narrowestWidths: The least width each column can take.
    ///   - widestWidths: The width each column takes when nothing in it wraps or shrinks.
    ///   - availableWidth: The width offered to the columns together, without the space
    ///     between them; nil when the table may take any width.
    static func columnWidths(
      narrowestWidths: [CGFloat],
      widestWidths: [CGFloat],
      availableWidth: CGFloat?
    ) -> [CGFloat] {
      let widestTotal = widestWidths.reduce(0, +)
      guard let availableWidth, availableWidth < widestTotal else {
        return widestWidths
      }

      let narrowestTotal = narrowestWidths.reduce(0, +)
      guard availableWidth > narrowestTotal else {
        return narrowestWidths
      }

      // Each column gives up the same share of the width it could give up.
      let keptShare = (availableWidth - narrowestTotal) / (widestTotal - narrowestTotal)
      return zip(narrowestWidths, widestWidths).map { narrowestWidth, widestWidth in
        // Whole points, so that no column starts between two points, where rounding its
        // frame would leave its text less width than it was measured for.
        (narrowestWidth + (widestWidth - narrowestWidth) * keptShare).rounded(.down)
      }
    }

    /// The table's cells and the two limits of each column, which no offered width changes.
    fileprivate struct Contents {
      /// What each subview is, by subview index.
      var roles: [TableColumnsLayoutRole?] = []
      var rowCount = 0
      var widestWidths: [CGFloat] = []
      /// Measured only once a table is offered less width than it asks for: the hidden copies
      /// that tell it are a second text for each cell that can wrap.
      var narrowestWidths: [CGFloat]?
    }

    fileprivate struct Arrangement {
      var spacing = CGSize.zero
      var columnWidths: [CGFloat] = []
      var columnMinX: [CGFloat] = []
      var rowHeights: [CGFloat] = []
      var rowMinY: [CGFloat] = []
      /// The height of each visible cell at its column's width, by subview index.
      var cellHeights: [Int: CGFloat] = [:]
      var size = CGSize.zero
    }

    private func contents(of subviews: Subviews) -> Contents {
      var contents = Contents()
      contents.roles = subviews.map { subview in subview[TableColumnsLayoutRoleKey.self] }
      var columnCount = 0
      var cellsWithWidestWidthProbe: Set<TableCell.Identifier> = []

      for role in contents.roles {
        switch role {
        case .cell(let row, let column):
          contents.rowCount = max(contents.rowCount, row + 1)
          columnCount = max(columnCount, column + 1)
        case .widestWidthProbe(let row, let column):
          cellsWithWidestWidthProbe.insert(.init(row: row, column: column))
        case .narrowestWidthProbe, nil:
          break
        }
      }

      contents.widestWidths = [CGFloat](repeating: 0, count: columnCount)
      for (role, subview) in zip(contents.roles, subviews) {
        switch role {
        case .widestWidthProbe(_, let column):
          contents.widestWidths[column] = max(contents.widestWidths[column], Self.width(of: subview))
        case .cell(let row, let column):
          guard !cellsWithWidestWidthProbe.contains(.init(row: row, column: column)) else { break }
          contents.widestWidths[column] = max(contents.widestWidths[column], Self.width(of: subview))
        case .narrowestWidthProbe, nil:
          break
        }
      }
      return contents
    }

    /// The least width each column can take: the hidden copies' widths, and the width on one line
    /// of a cell that has none.
    private func narrowestWidths(of subviews: Subviews, in contents: Contents) -> [CGFloat] {
      if let measuredNarrowestWidths {
        // The keeper's view tells what the cells are drawn in once it is asked for its size.
        for (role, subview) in zip(contents.roles, subviews) where role == nil { _ = subview.sizeThatFits(.zero) }
        let measured = MainActor.assumeIsolated { measuredNarrowestWidths.columnWidths() }
        // Until the hidden copies are made for cells that could not be measured, they stay on one line.
        guard let measured, measured.count == contents.widestWidths.count else { return contents.widestWidths }
        return zip(measured, contents.widestWidths).map { narrowest, widest in min(narrowest, widest) }
      }
      var narrowestWidths = [CGFloat](repeating: 0, count: contents.widestWidths.count)
      var cellsWithNarrowestWidthProbe: Set<TableCell.Identifier> = []
      for case .narrowestWidthProbe(let row, let column) in contents.roles {
        cellsWithNarrowestWidthProbe.insert(.init(row: row, column: column))
      }
      for (role, subview) in zip(contents.roles, subviews) {
        switch role {
        case .narrowestWidthProbe(_, let column):
          narrowestWidths[column] = max(narrowestWidths[column], Self.width(of: subview))
        case .cell(let row, let column):
          guard !cellsWithNarrowestWidthProbe.contains(.init(row: row, column: column)) else {
            break
          }
          narrowestWidths[column] = max(narrowestWidths[column], Self.width(of: subview))
        case .widestWidthProbe, nil:
          break
        }
      }
      return zip(narrowestWidths, contents.widestWidths).map { narrowest, widest in
        min(narrowest, widest)
      }
    }

    /// The width a cell or probe asks for, rounded up to whole points: a frame that starts between
    /// two points is rounded to them, and a cell made a fraction narrower than its text wraps it.
    private static func width(of subview: Subviews.Element) -> CGFloat {
      subview.sizeThatFits(.unspecified).width.rounded(.up)
    }

    private func arrangement(proposedWidth: CGFloat?, subviews: Subviews, cache: inout Cache)
      -> Arrangement
    {
      var contents = cache.contents ?? contents(of: subviews)
      defer { cache.contents = contents }
      let columnCount = contents.widestWidths.count
      guard contents.rowCount > 0, columnCount > 0 else {
        return Arrangement()
      }

      let spacingWidth = horizontalSpacing * CGFloat(columnCount - 1)
      let availableWidth = proposedWidth.flatMap { proposedWidth in
        proposedWidth.isFinite ? max(proposedWidth - spacingWidth, 0) : nil
      }
      var columnWidths = contents.widestWidths
      if let availableWidth, availableWidth < columnWidths.reduce(0, +) {
        let narrowestWidths =
          contents.narrowestWidths ?? narrowestWidths(of: subviews, in: contents)
        contents.narrowestWidths = narrowestWidths
        columnWidths = Self.columnWidths(
          narrowestWidths: narrowestWidths,
          widestWidths: contents.widestWidths,
          availableWidth: availableWidth
        )
      }
      // Everything else follows from the columns' widths, which many offered widths share.
      let spacing = CGSize(width: horizontalSpacing, height: verticalSpacing)
      let known = cache.arrangements.last { known in
        known.columnWidths == columnWidths && known.spacing == spacing
      }
      if let known {
        return known
      }

      var arrangement = Arrangement()
      arrangement.spacing = spacing
      arrangement.columnWidths = columnWidths
      arrangement.rowHeights = [CGFloat](repeating: 0, count: contents.rowCount)
      for (subviewIndex, subview) in zip(subviews.indices, subviews) {
        guard case .cell(let row, let column) = contents.roles[subviewIndex] else {
          continue
        }
        let cellHeight = subview.sizeThatFits(
          ProposedViewSize(width: arrangement.columnWidths[column], height: nil)
        ).height
        arrangement.cellHeights[subviewIndex] = cellHeight
        arrangement.rowHeights[row] = max(arrangement.rowHeights[row], cellHeight)
      }

      var nextColumnMinX: CGFloat = 0
      for columnWidth in arrangement.columnWidths {
        arrangement.columnMinX.append(nextColumnMinX)
        nextColumnMinX += columnWidth + horizontalSpacing
      }

      var nextRowMinY: CGFloat = 0
      for rowHeight in arrangement.rowHeights {
        arrangement.rowMinY.append(nextRowMinY)
        nextRowMinY += rowHeight + verticalSpacing
      }

      arrangement.size = CGSize(
        width: nextColumnMinX - horizontalSpacing,
        height: nextRowMinY - verticalSpacing
      )
      if cache.arrangements.count == Cache.maximumArrangementCount {
        cache.arrangements.removeFirst()
      }
      cache.arrangements.append(arrangement)
      return arrangement
    }
  }
}
