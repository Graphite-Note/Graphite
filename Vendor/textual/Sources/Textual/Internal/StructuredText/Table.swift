import SwiftUI

// MARK: - Overview
//
// Table uses a two-pass layout system. The first pass renders cells which emit their bounds via
// preferences. The second pass collects all cell bounds, transforms them from anchor coordinates
// to geometry coordinates, and builds a `TableLayout` that the style uses to render overlays
// (such as grid lines) and backgrounds with precise cell positions.
//
// Graphite patch: `TableColumnsLayout` gives the columns their widths; see its overview.

extension StructuredText {
  struct Table: View {
    @Environment(\.tableStyle) private var tableStyle
    @Environment(\.textEnvironment) private var textEnvironment

    @Environment(\.makesTableRowsOnDemand) private var makesRowsOnDemand
    @Environment(\.mostTableRowsMadeAtOnce) private var mostRowsMadeAtOnce

    @State private var spacing = TableCell.Spacing()
    @State private var splitContent = SplitContent()
    @State private var narrowestWidths = TableNarrowestWidths()

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    private let columns: [PresentationIntent.TableColumn]
    /// Graphite patch 64: the direction the table runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(
      intent: PresentationIntent.IntentType?,
      content: AttributedSubstring,
      columns: [PresentationIntent.TableColumn],
      direction: LayoutDirection?
    ) {
      self.intent = intent
      self.content = content
      self.columns = columns
      self.direction = direction
    }

    var body: some View {
      let configuration = TableStyleConfiguration(
        label: .init(label),
        indentationLevel: indentationLevel
      )
      let resolvedStyle = tableStyle.resolve(configuration: configuration)
        // Graphite patch: set only when it changes; the same spacing set again laid the
        // table out again.
        .onPreferenceChange(TableCell.SpacingKey.self) { @MainActor newSpacing in
          if spacing != newSpacing { spacing = newSpacing }
        }

      AnyView(resolvedStyle)
    }

    /// Graphite patch 67: a big table makes its rows on demand where the host asks for it (`TableRowsOnDemand`).
    @ViewBuilder
    private var label: some View {
      let cellContents = splitContent.cellContents(in: content, tableIntent: intent, columnCount: columns.count)
      if makesRowsOnDemand, cellContents.count > mostRowsMadeAtOnce {
        TableRowsOnDemand(
          contents: cellContents,
          contentMark: splitContent.count,
          alignments: columns.indices.map(alignment(for:)),
          direction: direction,
          spacing: CGSize(
            width: spacing.horizontal ?? TableColumnsLayout.defaultCellSpacing,
            height: spacing.vertical ?? TableColumnsLayout.defaultCellSpacing
          ),
          // Its cells could not be measured without views, so their hidden copies tell the widths.
          wholeTable: AnyView(wholeTable(of: cellContents, measuredNarrowestWidths: nil))
        )
      } else {
        wholeTable(of: cellContents, measuredNarrowestWidths: narrowestWidthsWithoutProbes(of: cellContents))
      }
    }

    /// Graphite patch 67: the cells last split out of the table's text, split again only when that changes. Not
    /// observed, as the text's styled copy is not (`WithInlineStyle.StyledText`).
    @MainActor final class SplitContent {
      private var content: AttributedSubstring?
      private var columnCount = 0
      private var cellContents: [[AttributedSubstring]] = []
      /// Counts the texts split.
      private(set) var count = 0

      func cellContents(
        in content: AttributedSubstring, tableIntent: PresentationIntent.IntentType?, columnCount: Int
      ) -> [[AttributedSubstring]] {
        if let split = self.content, columnCount == self.columnCount, split == content { return cellContents }
        cellContents = Table.cellContents(in: content, tableIntent: tableIntent, columnCount: columnCount)
        self.content = content
        self.columnCount = columnCount
        count += 1
        return cellContents
      }
    }

    /// Graphite patch 70: tells how narrow the columns can be without hidden copies of the cells, on a screen and for a
    /// table without pictures, whose cells need copies in any case.
    private func narrowestWidthsWithoutProbes(of cellContents: [[AttributedSubstring]]) -> TableNarrowestWidths? {
      guard makesRowsOnDemand, !narrowestWidths.needsHiddenCopies else { return nil }
      let hasPictures = cellContents.contains { cells in
        cells.contains { cell in cell.hasAttachmentsThatFitTheirWidth(in: textEnvironment) }
      }
      guard !hasPictures else { return nil }
      narrowestWidths.take(cellContents, contentMark: splitContent.count)
      return narrowestWidths
    }

    /// Graphite patch 70: `measuredNarrowestWidths` tells how narrow the columns can be; without it, hidden copies of the cells do.
    private func wholeTable(of cellContents: [[AttributedSubstring]], measuredNarrowestWidths: TableNarrowestWidths?) -> some View {
      // Graphite patch: `TableColumnsLayout` in place of `Grid`, so that a table offered less
      // width than its content wraps its text and shrinks its images to fit.
      TableColumnsLayout(
        horizontalSpacing: spacing.horizontal ?? TableColumnsLayout.defaultCellSpacing,
        verticalSpacing: spacing.vertical ?? TableColumnsLayout.defaultCellSpacing,
        measuredNarrowestWidths: measuredNarrowestWidths
      ) {
        if let measuredNarrowestWidths { TableEnvironmentKeeper(widths: measuredNarrowestWidths) }
        ForEach(cellContents.indices, id: \.self) { rowIndex in
          ForEach(cellContents[rowIndex].indices, id: \.self) { columnIndex in
            let cellContent = cellContents[rowIndex][columnIndex]
            let fitsAttachmentsToColumn = measuredNarrowestWidths == nil && cellContent.hasAttachmentsThatFitTheirWidth(
              in: textEnvironment
            )

            TableCell(
              cellContent,
              row: rowIndex,
              column: columnIndex,
              alignment: alignment(for: columnIndex),
              direction: direction.map { direction in cellContent.directionOfFirstLetter ?? direction },
              tableDirection: direction,
              fitsAttachmentsToColumn: fitsAttachmentsToColumn
            )
            .layoutValue(
              key: TableColumnsLayoutRoleKey.self,
              value: .cell(row: rowIndex, column: columnIndex)
            )

            if fitsAttachmentsToColumn || (measuredNarrowestWidths == nil && cellContent.hasWordBreaks) {
              TableCellWidthProbe(
                cellContent, row: rowIndex, column: columnIndex, width: .narrowest
              )
              .layoutValue(
                key: TableColumnsLayoutRoleKey.self,
                value: .narrowestWidthProbe(row: rowIndex, column: columnIndex)
              )
            }

            if fitsAttachmentsToColumn {
              TableCellWidthProbe(cellContent, row: rowIndex, column: columnIndex, width: .widest)
                .layoutValue(
                  key: TableColumnsLayoutRoleKey.self,
                  value: .widestWidthProbe(row: rowIndex, column: columnIndex)
                )
            }
          }
        }
      }
    }

    /// Graphite patch: the content of every cell of the table, by row and then column.
    ///
    /// A cell with nothing in it has no text, so the attributed string has no run for it, and
    /// a row of such cells has none either. Upstream laid out the cells that have runs one
    /// after another, so the header `| | A | B |` put "A" over the first column. Here a cell
    /// goes to the row and column its intent names, and a place without a run gets an empty
    /// cell, so every row has every column.
    static func cellContents(
      in content: AttributedSubstring,
      tableIntent: PresentationIntent.IntentType?,
      columnCount: Int
    ) -> [[AttributedSubstring]] {
      let emptyContent = content[content.startIndex..<content.startIndex]
      var rows: [[AttributedSubstring]] = []

      for rowRun in content.blockRuns(parent: tableIntent) {
        // A row or cell that names no place, or one already taken, follows the one before.
        let rowIndex = max(rowRun.intent?.tableRowIndex ?? rows.count, rows.count)
        rows.append(contentsOf: Array(repeating: [], count: rowIndex - rows.count))

        let rowContent = content[rowRun.range]
        var cells: [AttributedSubstring] = []
        for cellRun in rowContent.blockRuns(parent: rowRun.intent) {
          let columnIndex = max(cellRun.intent?.tableColumnIndex ?? cells.count, cells.count)
          cells.append(
            contentsOf: Array(repeating: emptyContent, count: columnIndex - cells.count)
          )
          cells.append(rowContent[cellRun.range])
        }
        rows.append(cells)
      }

      let widestRowCount = rows.map(\.count).max() ?? 0
      let filledColumnCount = max(columnCount, widestRowCount)
      return rows.map { cells in
        cells + Array(repeating: emptyContent, count: filledColumnCount - cells.count)
      }
    }

    private var indentationLevel: Int {
      content.runs.first?.presentationIntent?.indentationLevel ?? 0
    }

    private func alignment(for columnIndex: Int) -> HorizontalAlignment {
      guard columnIndex < columns.count else {
        return .leading
      }

      switch columns[columnIndex].alignment {
      case .left:
        return .leading
      case .center:
        return .center
      case .right:
        return .trailing
      @unknown default:
        return .leading
      }
    }
  }
}

extension PresentationIntent.IntentType {
  /// The row of a table this intent names, counting the header row as the first.
  fileprivate var tableRowIndex: Int? {
    switch kind {
    case .tableHeaderRow:
      return 0
    case .tableRow(let rowIndex):
      return rowIndex
    default:
      return nil
    }
  }

  /// The column of a table this intent names.
  fileprivate var tableColumnIndex: Int? {
    guard case .tableCell(let columnIndex) = kind else {
      return nil
    }
    return columnIndex
  }
}
