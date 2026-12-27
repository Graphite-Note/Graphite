/**
 * File: TableNarrowestWidths.swift
 * --------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 70: how narrow the columns of a small table can be, worked out only once a table has to know.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Observation
import SwiftUI

// MARK: - Overview
//
// How narrow a column can be was told by a hidden copy of each cell that can wrap (`TableCellWidthProbe`).
// Most tables fit the width they are offered and never ask, but SwiftUI made the copies all the same: a
// second set of views for the cells, in every table that came on screen.
//
// Here the texts are measured without views, as those of a big table are (`TableRows`), and only when the
// table is offered less width than its cells take on one line.

extension StructuredText {
  /// The least width of each column of a table, measured when it is first asked for.
  @MainActor @Observable final class TableNarrowestWidths {
    /// Whether the cells could not be measured, so that the table needs the hidden copies after all.
    private(set) var needsHiddenCopies = false
    /// What the cells are drawn in, told by `TableEnvironmentKeeper`.
    @ObservationIgnored fileprivate var environment: EnvironmentValues?
    @ObservationIgnored private var contents: [[AttributedSubstring]] = []
    @ObservationIgnored private var contentMark = 0
    @ObservationIgnored private lazy var rows = TableRows(remembersItsCells: false)

    /// Takes the cells of the table; `contentMark` is another number for other cells.
    func take(_ contents: [[AttributedSubstring]], contentMark: Int) {
      self.contents = contents
      self.contentMark = contentMark
    }

    /// The least width of each column; nil where the cells could not be measured.
    func columnWidths() -> [CGFloat]? {
      if let environment, let widths = rows.narrowestColumnWidths(of: contents, contentMark: contentMark, in: environment) { return widths }
      // Told after the layout that asks, which must not change what it depends on.
      Task { needsHiddenCopies = true }
      return nil
    }
  }

  /// A subview of the table's layout that shows nothing and tells `widths` what the cells are drawn in, so that the
  /// table itself does not depend on all of its surroundings.
  struct TableEnvironmentKeeper: View {
    @Environment(\.self) private var environment

    let widths: TableNarrowestWidths

    var body: some View {
      widths.environment = environment
      return Color.clear.frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
    }
  }
}
