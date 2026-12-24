/**
 * File: BigTableTextLayouts.swift
 * -------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: the text selection's view of the cells of a big table that are not drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // The text selection counts the texts of a view one after another and copies what lies between two places. A big
  // table draws the rows around its visible part only (`TableRowsOnDemand`), so the texts of the others were missing
  // from a copy, and the count of every text changed as the table scrolled.
  //
  // The drawn texts of such a table carry the table's texts (`TablePlaceAttribute`). Here the whole table takes their
  // place: each cell with a text, by row and then column, as it is drawn where it is, and as an `UndrawnTableText`
  // where it is not. Every text keeps its number, whichever rows are drawn.

  extension Text.Layout {
    /// The cell of a big table the text is.
    var placeInBigTable: TablePlaceAttribute? {
      lazy.compactMap(\.first).first?[TablePlaceAttribute.self]
    }
  }

  /// The layouts of a view's texts, with those of big tables' cells that are not drawn.
  struct TextLayoutsWithBigTables {
    private(set) var layouts: [any TextLayout] = []
    /// Where each cell of a big table is in `layouts`, by the table.
    private var cellIndices: [ObjectIdentifier: [StructuredText.TableCell.Identifier: Int]] = [:]

    /// The cells of each big table at one moment.
    struct TableContents {
      private var cells: [ObjectIdentifier: [[AttributedSubstring]]] = [:]

      init(_ tables: some Sequence<StructuredText.TableTexts>) {
        for texts in tables { cells[ObjectIdentifier(texts)] = texts.contents }
      }

      subscript(texts: StructuredText.TableTexts) -> [[AttributedSubstring]] { cells[ObjectIdentifier(texts)] ?? texts.contents }
    }

    init(drawnLayouts: [LiveTextLayout], tableContents: TableContents) {
      let places = drawnLayouts.map(\.base.placeInBigTable)
      var index = 0
      while index < drawnLayouts.count {
        guard let texts = places[index]?.texts else {
          layouts.append(drawnLayouts[index])
          index += 1
          continue
        }
        var cells: [StructuredText.TableCell.Identifier: LiveTextLayout] = [:]
        while index < drawnLayouts.count, let place = places[index], place.texts === texts {
          cells[.init(row: place.row, column: place.column)] = drawnLayouts[index]
          index += 1
        }
        append(texts, reading: tableContents[texts], drawnAs: cells)
      }
    }

    private mutating func append(
      _ texts: StructuredText.TableTexts, reading contents: [[AttributedSubstring]], drawnAs drawnCells: [StructuredText.TableCell.Identifier: LiveTextLayout]
    ) {
      let origins = UndrawnTableText.Origins(of: drawnCells, in: texts.places)
      var indices: [StructuredText.TableCell.Identifier: Int] = [:]
      for (row, cells) in contents.enumerated() {
        for (column, cell) in cells.enumerated() where !cell.characters.isEmpty {
          let identifier = StructuredText.TableCell.Identifier(row: row, column: column)
          indices[identifier] = layouts.count
          layouts.append(
            drawnCells[identifier]
              ?? UndrawnTableText(
                cell, layoutDirection: cell.directionOfFirstLetter ?? texts.layoutDirection,
                frame: origins.frame(ofTextIn: identifier, in: texts.places))
          )
        }
      }
      cellIndices[ObjectIdentifier(texts)] = indices
    }

    /// The number of the text laid out in `layout`, if it is one of a big table's.
    func index(of layout: Text.Layout) -> Int? {
      guard let place = layout.placeInBigTable else { return nil }
      return cellIndices[ObjectIdentifier(place.texts)]?[.init(row: place.row, column: place.column)]
    }
  }

  /// The text of a cell that is not drawn: one line of characters of equal width where the cell lies. It is out of
  /// sight, so nobody points at it; it is there to be selected with what is around it, and copied.
  final class UndrawnTableText: TextLayout {
    /// Where the texts of a table's cells begin in the text view, told by those that are drawn.
    struct Origins {
      private var tableMinY: CGFloat = 0
      private var textMinX: [Int: CGFloat] = [:]

      init(of drawnCells: [StructuredText.TableCell.Identifier: LiveTextLayout], in places: StructuredText.TableTexts.Places) {
        for (cell, layout) in drawnCells where cell.row < places.rowMinY.count && cell.row < places.rowHeights.count {
          let frame = layout.frame
          tableMinY = frame.midY - places.rowMinY[cell.row] - places.rowHeights[cell.row] / 2
          textMinX[cell.column] = min(textMinX[cell.column] ?? .greatestFiniteMagnitude, frame.minX)
        }
      }

      func frame(ofTextIn cell: StructuredText.TableCell.Identifier, in places: StructuredText.TableTexts.Places) -> CGRect {
        guard cell.row < places.rowHeights.count, cell.column < places.columnWidths.count else {
          return CGRect(x: 0, y: tableMinY, width: 1, height: 1)
        }
        return CGRect(
          x: textMinX[cell.column] ?? textMinX.values.min() ?? 0,
          y: tableMinY + places.rowMinY[cell.row] + places.room.height / 2,
          width: max(places.columnWidths[cell.column] - places.room.width, 1),
          height: max(places.rowHeights[cell.row] - places.room.height, 1)
        )
      }
    }

    private struct Line: TextLine {
      let origin = CGPoint.zero
      let typographicBounds: CGRect
      let runs: [any TextRun]
    }

    private struct Run: TextRun {
      let layoutDirection = LayoutDirection.leftToRight
      let typographicBounds: CGRect
      let url: URL? = nil
      let slices: [any TextRunSlice]
    }

    private struct Slice: TextRunSlice {
      let typographicBounds: CGRect
      let characterRange: Range<Int>
    }

    let origin: CGPoint
    let bounds: CGRect
    private let content: AttributedSubstring
    private let layoutDirection: LayoutDirection
    private(set) lazy var attributedString: NSAttributedString = content.copiedAsDrawn(in: layoutDirection)
    private(set) lazy var lines: [any TextLine] = makeLines()

    /// - Parameter layoutDirection: The direction the cell is drawn in.
    init(_ content: AttributedSubstring, layoutDirection: LayoutDirection, frame: CGRect) {
      self.content = content
      self.layoutDirection = layoutDirection
      origin = frame.origin
      bounds = CGRect(origin: .zero, size: frame.size)
    }

    private func makeLines() -> [any TextLine] {
      let string = attributedString.string as NSString
      var ranges: [Range<Int>] = []
      string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byComposedCharacterSequences) { _, range, _, _ in
        ranges.append(range.lowerBound..<range.upperBound)
      }
      let width = bounds.width / CGFloat(max(ranges.count, 1))
      let slices = ranges.enumerated().map { index, range in
        Slice(typographicBounds: CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height), characterRange: range)
      }
      return [Line(typographicBounds: bounds, runs: [Run(typographicBounds: bounds, slices: slices)])]
    }
  }

  extension AttributedSubstring {
    /// The text as the selection reads it from a drawn one, where each attachment stands for one character.
    fileprivate func copiedAsDrawn(in layoutDirection: LayoutDirection) -> NSAttributedString {
      let text = NSMutableAttributedString()
      var formulaIsolates = FormulaDirectionIsolates(for: self, in: layoutDirection)
      for run in runs {
        let isolates = formulaIsolates.beforeRun(with: run.textual.attachment)
        if !isolates.isEmpty { text.append(NSAttributedString(string: isolates)) }
        let characters = run.textual.attachment == nil ? String(self[run.range].characters) : "\u{FFFC}"
        // Attributes of other scopes are how the text looks, which a copy does not have. Bold and code are drawn as a font,
        // so a drawn text no longer says it is either, and a copy is to be the same whichever rows are drawn.
        var attributes = run.attributes
        attributes.inlinePresentationIntent = nil
        let copied = AttributedString(characters, attributes: attributes)
        text.append((try? NSAttributedString(copied, including: \.textual)) ?? NSAttributedString(string: characters))
      }
      return text
    }
  }
#endif
