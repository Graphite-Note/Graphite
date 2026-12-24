/**
 * File: TableTexts.swift
 * ----------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: the texts of a big table's cells and their places, for the text selection.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI

extension StructuredText {
  /// The texts of all cells of a table that makes its rows on demand, and where they lie.
  ///
  /// Each text drawn in the table carries it (`TablePlaceAttribute`), so the text selection, which knows a text by
  /// what is drawn of it, finds the cells without views too (`LiveTextLayoutCollection`).
  final class TableTexts {
    /// The cells, by row and then column.
    private(set) var contents: [[AttributedSubstring]] = []
    /// The direction the table runs in, and with it each cell without a letter.
    private(set) var layoutDirection = LayoutDirection.leftToRight
    /// The first row below the header with a text. It always has views, so at least one text of the table is drawn.
    private(set) var firstRowWithText: Int?
    private(set) var places = Places()

    struct Places {
      var columnMinX: [CGFloat] = []
      var columnWidths: [CGFloat] = []
      var rowMinY: [CGFloat] = []
      var rowHeights: [CGFloat] = []
      /// What the cell style leaves around a text.
      var room = CGSize.zero
    }

    func take(_ contents: [[AttributedSubstring]], layoutDirection: LayoutDirection) {
      self.contents = contents
      self.layoutDirection = layoutDirection
      firstRowWithText = contents.indices.dropFirst().first { row in contents[row].contains { cell in !cell.characters.isEmpty } }
    }

    func place(at places: Places) { self.places = places }
  }
}

/// Which cell of a big table a text is.
struct TablePlaceAttribute: TextAttribute, Hashable {
  let texts: StructuredText.TableTexts
  let row: Int
  let column: Int
  /// Another number for other cells, in the row that always has views (`TableTexts.firstRowWithText`), and 0 in the
  /// others. A change of cells without views changes no drawn text, and the selection would not learn of it.
  let revision: Int

  static func == (attribute: Self, other: Self) -> Bool {
    attribute.texts === other.texts && attribute.row == other.row && attribute.column == other.column && attribute.revision == other.revision
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(texts))
    hasher.combine(row)
    hasher.combine(column)
    hasher.combine(revision)
  }
}

extension EnvironmentValues {
  /// The cell of a big table the text is in; nil outside one.
  @Entry var placeInBigTable: TablePlaceAttribute? = nil
}
