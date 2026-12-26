/**
 * File: TableRowsOnDemand.swift
 * -----------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: a big table that has views only for the rows near its visible part.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 26/12/2026
 */

import SwiftUI

// MARK: - Overview
//
// `Table` makes a view for each cell, and for each its padding, its selection, its links and the place
// it reports. A table of 1,000 rows took seconds to show, and each step of a scroll moved all of them.
//
// Here the widths of the columns and the heights of the rows are worked out from the texts alone
// (`TableRows`), for the whole table, so nothing changes its place or its size as the table scrolls.
// Views are made of the rows around the visible part (`TableVisibleAreaView`), by the same `TableCell`
// as in a small table, and let go when they are far from it.
//
// The rows lie over a frame of the whole table's size, which makes no view (`TableFrameLayout`). So a row
// that comes or goes leaves the layout around the table alone: a lazy stack laid out anew in the middle
// of a scroll lost a step of it. Only the row being edited is in the frame, as it grows with its field.
//
// What needs the whole table is told without its views: a style and an editor are given the places of
// all cells (`TableCell.Bounds`), and the text selection the texts of all (`TableTexts`).
//
// A host asks for it with `tableRowsOnDemand`. One that prints or draws a whole text into a picture
// does not, so that every row is there.

extension StructuredText {
  struct TableRowsOnDemand: View {
    @Environment(\.self) private var environment
    @Environment(\.textEnvironment) private var textEnvironment
    @Environment(\.inlineStyle) private var inlineStyle
    @Environment(\.tableCellStyle) private var tableCellStyle
    @Environment(\.displayScale) private var displayScale
    @Environment(\.keptTableRow) private var keptRow
    @State private var rows = TableRows()

    let contents: [[AttributedSubstring]]
    /// Another number for other contents.
    let contentMark: Int
    let alignments: [HorizontalAlignment]
    let direction: LayoutDirection?
    let spacing: CGSize
    /// The table with a view for each cell, for one whose cells could not be measured.
    let wholeTable: AnyView

    var body: some View {
      let isMeasured = rows.take(
        contents, contentMark: contentMark,
        environmentMark: AnyHashable(EnvironmentMark(text: textEnvironment, inlineStyle: inlineStyle, displayScale: displayScale)),
        measurer: TableCellMeasurer(style: tableCellStyle, environment: environment), textEnvironment: textEnvironment
      )
      if isMeasured {
        TableFrameLayout(rows: rows, revision: rows.revision, correctionCount: rows.correctionCount, spacing: spacing) {
          if let keptRow, contents.indices.contains(keptRow) { cells(ofRow: keptRow) }
        }
        .overlay(alignment: .topLeading) {
          BuiltTableRows(rows: rows, revision: rows.revision, keptRow: keptRow, spacing: spacing, cells: cells)
        }
        .background { TableVisibleAreaReader(rows: rows) }
        // The scroll view's size too: one that only becomes higher, as when a keyboard goes, shows more and moves nothing.
        .onGeometryChange(for: Place.self) { geometry in
          Place(frame: geometry.frame(in: .global), scrollArea: geometry.bounds(of: .scrollView))
        } action: { [rows] place in
          rows.makeFirstRows(in: place.scrollArea)
          rows.visibleArea?.update()
          // SwiftUI may tell of a move before it has moved the platform view, which hears nothing of it afterwards.
          rows.visibleArea?.updateSoon()
        }
      } else {
        wholeTable
      }
    }

    private func cells(ofRow row: Int) -> TableRowCells {
      TableRowCells(
        rows: rows, contents: contents[row], row: row, revision: row == rows.texts.firstRowWithText ? rows.revision : 0,
        alignments: alignments, direction: direction
      )
    }

    private struct Place: Equatable {
      let frame: CGRect
      /// What the scroll view around the table shows, in the table's coordinates.
      let scrollArea: CGRect?
    }

    private struct EnvironmentMark: Hashable {
      let text: TextEnvironmentValues
      let inlineStyle: InlineStyle
      let displayScale: CGFloat
    }
  }

  /// The rows that have views, where they lie in the table. A view of its own, so that a scroll updates nothing else.
  private struct BuiltTableRows: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.layoutDirection) private var layoutDirection
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      @Environment(\.textSelectionModel) private var selectionModel
    #endif

    let rows: TableRows
    let revision: Int
    /// The row in the table's frame, which is not made here a second time.
    let keptRow: Int?
    let spacing: CGSize
    let cells: (_ row: Int) -> TableRowCells

    var body: some View {
      TableRowsLayout(rows: rows, revision: revision, spacing: spacing) {
        ForEach(rows.rowsToMake(except: keptRow), id: \.self) { row in cells(row) }
      }
      .anchorPreference(key: TableCell.BoundsKey.self, value: .bounds) { [rows, revision, builtRows = rows.builtRows] anchor in
        TableCell.Bounds(
          wholeTable: .init(
            bounds: anchor, texts: rows.texts, drawnRows: builtRows, revision: revision, runsRightToLeft: layoutDirection == .rightToLeft,
            displayScale: displayScale
          )
        )
      }
      #if TEXTUAL_ENABLE_TEXT_SELECTION
        // The rows that came are marked where their texts lie, as the others are.
        .onChange(of: rows.builtRows) {
          #if canImport(UIKit)
            if let selectionModel, selectionModel.hasSelection { selectionModel.readLayoutsAgain() }
          #else
            // The pointer may lie on a link of a row that came; a touch on iOS reads the texts itself.
            selectionModel?.readLayoutsOnceAtRest()
          #endif
        }
      #endif
    }
  }

  /// The cells of one row.
  private struct TableRowCells: View {
    let rows: TableRows
    let contents: [AttributedSubstring]
    let row: Int
    let revision: Int
    let alignments: [HorizontalAlignment]
    let direction: LayoutDirection?

    var body: some View {
      ForEach(contents.indices, id: \.self) { column in
        let content = contents[column]
        TableCell(
          content,
          row: row,
          column: column,
          alignment: column < alignments.count ? alignments[column] : .leading,
          direction: direction.map { direction in content.directionOfFirstLetter ?? direction },
          tableDirection: direction,
          fitsAttachmentsToColumn: rows.fitsAttachmentsToColumn(row: row, column: column),
          placeInBigTable: .init(texts: rows.texts, row: row, column: column, revision: revision),
          firstContentWidth: rows.contentWidth(row: row, column: column)
        )
        .layoutValue(key: TableColumnsLayoutRoleKey.self, value: .cell(row: row, column: column))
      }
    }
  }

  /// As large as the whole table, with the row in it that keeps its views, if there is one.
  private struct TableFrameLayout: Layout {
    let rows: TableRows
    /// These two make the layout another one when the cells or the heights of rows change.
    let revision: Int
    let correctionCount: Int
    let spacing: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      MainActor.assumeIsolated {
        let arrangement = rows.arrangement(offeredWidth: proposal.width, spacing: spacing)
        arrangement.take(heightOfKeptRow: TablePlacedCells(subviews, in: arrangement).rowHeights)
        return arrangement.size
      }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      MainActor.assumeIsolated {
        let arrangement = rows.arrangement(offeredWidth: proposal.width, spacing: spacing)
        rows.wasPlaced(in: arrangement)
        TablePlacedCells(subviews, in: arrangement).place(in: arrangement, at: bounds.origin)
      }
    }
  }

  /// Places the rows that have views where they lie in the whole table, whose size it is offered.
  private struct TableRowsLayout: Layout {
    let rows: TableRows
    /// Makes the layout another one when the cells change.
    let revision: Int
    let spacing: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      MainActor.assumeIsolated {
        let arrangement = rows.arrangement(ofWidth: bounds.width, spacing: spacing)
        rows.wasPlaced(in: arrangement)
        let cells = TablePlacedCells(subviews, in: arrangement)
        cells.place(in: arrangement, at: bounds.origin)
        rows.correct(cells.rowHeights, in: arrangement)
      }
    }
  }

  /// The views of cells, as high as they are in their columns.
  @MainActor private struct TablePlacedCells {
    private let cells: [(place: TableCell.Identifier, height: CGFloat, view: LayoutSubview)]

    init(_ subviews: LayoutSubviews, in arrangement: TableRowsArrangement) {
      cells = subviews.compactMap { subview in
        guard case .cell(let row, let column) = subview[TableColumnsLayoutRoleKey.self] else { return nil }
        let height = subview.sizeThatFits(ProposedViewSize(width: arrangement.columnWidths[column], height: nil)).height
        return (.init(row: row, column: column), height, subview)
      }
    }

    /// The heights the rows need for these views. A cell being edited is as high as its field.
    var rowHeights: [Int: CGFloat] {
      cells.reduce(into: [:]) { heights, cell in heights[cell.place.row] = max(heights[cell.place.row] ?? 0, cell.height) }
    }

    func place(in arrangement: TableRowsArrangement, at origin: CGPoint) {
      let rowMinY = arrangement.rowMinY
      for (place, height, view) in cells {
        // Cells are centered in their row, as in `TableColumnsLayout`.
        view.place(
          at: CGPoint(
            x: origin.x + arrangement.columnMinX[place.column],
            y: origin.y + rowMinY[place.row] + (arrangement.rowHeights[place.row] - height) / 2
          ),
          proposal: ProposedViewSize(width: arrangement.columnWidths[place.column], height: height)
        )
      }
    }
  }
}

extension EnvironmentValues {
  /// Whether big tables make their rows on demand.
  @usableFromInline
  @Entry var makesTableRowsOnDemand = false
  /// A table of more rows than this makes them on demand, where the host asks for it.
  @Entry var mostTableRowsMadeAtOnce = 60
  /// A row that keeps its views wherever the table is scrolled to.
  @usableFromInline
  @Entry var keptTableRow: Int? = nil
}

extension TextualNamespace where Base: View {
  /// Graphite addition: lets a table of many rows make the views of a row only as it comes near the visible part of
  /// the table, for a text shown on a screen. One that is printed or drawn into a picture has to have every row.
  public func tableRowsOnDemand(_ isOnDemand: Bool = true) -> some View {
    base.environment(\.makesTableRowsOnDemand, isOnDemand)
  }

  /// Graphite addition: the row of a table whose views stay wherever the table is scrolled to, as one being edited.
  public func keptTableRow(_ row: Int?) -> some View {
    base.environment(\.keptTableRow, row)
  }
}
