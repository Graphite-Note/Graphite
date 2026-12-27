/**
 * File: TableRows.swift
 * ---------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: the rows of a big table: their sizes, and which of them have views now.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 27/12/2026
 */

import Observation
import SwiftUI

extension StructuredText {
  /// Where the rows and columns of a big table lie, as laid out for some offered width.
  @MainActor final class TableRowsArrangement {
    let columnWidths: [CGFloat]
    let columnMinX: [CGFloat]
    let width: CGFloat
    let spacing: CGSize
    private(set) var rowHeights: [CGFloat]
    /// The top of each row, and past them where a further row would begin.
    private var tops: [CGFloat] = []
    private var isStale = true
    private var keptRow: (row: Int, measuredHeight: CGFloat)?
    fileprivate init(columnWidths: [CGFloat], rowHeights: [CGFloat], spacing: CGSize) {
      self.columnWidths = columnWidths
      self.rowHeights = rowHeights
      self.spacing = spacing
      var minX: CGFloat = 0
      columnMinX = columnWidths.map { width in
        defer { minX += width + spacing.width }
        return minX
      }
      width = minX - spacing.width
    }

    var rowMinY: [CGFloat] {
      if isStale {
        isStale = false
        var minY: CGFloat = 0
        tops = rowHeights.map { height in
          defer { minY += height + spacing.height }
          return minY
        }
        tops.append(minY)
      }
      return tops
    }

    var size: CGSize { CGSize(width: width, height: (rowMinY.last ?? 0) - spacing.height) }

    /// Takes the height a row's views have where it is another than the one measured.
    func correct(height: CGFloat, ofRow row: Int) {
      guard abs(rowHeights[row] - height) > 0.01 else { return }
      rowHeights[row] = height
      isStale = true
    }

    /// Takes the height of the row that is being edited, by its row; without one, the row edited before has its measured
    /// height back.
    func take(heightOfKeptRow heights: [Int: CGFloat]) {
      if let keptRow, heights[keptRow.row] == nil {
        self.keptRow = nil
        correct(height: keptRow.measuredHeight, ofRow: keptRow.row)
      }
      for (row, height) in heights {
        if keptRow == nil { keptRow = (row, rowHeights[row]) }
        correct(height: height, ofRow: row)
      }
    }

    /// The rows from `top` to `bottom`, in the table's coordinates.
    func rows(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
      guard !rowHeights.isEmpty else { return 0..<0 }
      let first = row(at: top)
      return first..<max(row(at: bottom), first) + 1
    }

    /// The last row that begins at `verticalPosition` or above it.
    private func row(at verticalPosition: CGFloat) -> Int {
      let tops = rowMinY
      var lowest = 0, highest = rowHeights.count - 1
      while lowest < highest {
        let middle = (lowest + highest + 1) / 2
        if tops[middle] <= verticalPosition { lowest = middle } else { highest = middle - 1 }
      }
      return lowest
    }
  }

  /// The rows of a table that makes their views on demand.
  ///
  /// Only `builtRows` is observed, by the view that makes the rows, and `correctionCount`, by the table's frame.
  /// Everything else is worked out in the update that needs it, as the parts of a text are (`ParsedMarkup`).
  @MainActor @Observable final class TableRows {
    /// The rows around the visible part of the table, which have views.
    private(set) var builtRows: Range<Int> {
      get {
        access(keyPath: \.builtRows)
        return storedBuiltRows
      }
      set { withMutation(keyPath: \.builtRows) { storedBuiltRows = newValue } }
    }
    /// Set by itself in the update that makes the rows, which must not change what it observes.
    @ObservationIgnored private var storedBuiltRows = 0..<0

    /// Counts the times views of rows were higher or lower than measured.
    private(set) var correctionCount = 0

    /// The cells, by row and then column.
    @ObservationIgnored private(set) var contents: [[AttributedSubstring]] = []
    /// Counts the changes of the cells and of what they are measured in.
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored weak var visibleArea: TableVisibleAreaView?
    /// The texts of the cells and where they lie, for the text selection.
    @ObservationIgnored let texts = TableTexts()
    /// The arrangement the rows were last placed in.
    @ObservationIgnored private(set) var placed: TableRowsArrangement?

    @ObservationIgnored private var hasFirstRows = false
    /// The table measured before this one, which this one may take the place of.
    @ObservationIgnored private weak var tableBefore: TableRows?
    @ObservationIgnored private var contentMark: Int?
    @ObservationIgnored private var environmentMark: AnyHashable?
    @ObservationIgnored private var measurer: TableCellMeasurer?
    @ObservationIgnored private var measurements: [[TableCellMeasurement]] = []
    /// What was measured, by what the cells read, of the header and of the other rows.
    @ObservationIgnored private var knownHeaderCells: [TableCellMeasurement.Content: TableCellMeasurement] = [:]
    @ObservationIgnored private var knownCells: [TableCellMeasurement.Content: TableCellMeasurement] = [:]
    private struct MeasuredCells {
      let environmentMark: AnyHashable
      let headerCells: [TableCellMeasurement.Content: TableCellMeasurement]
      let cells: [TableCellMeasurement.Content: TableCellMeasurement]
      /// The table they were measured for, while it is there.
      weak var rows: TableRows?
    }
    /// What the table measured last knows. SwiftUI lets a table go that is scrolled well out of view and makes it again,
    /// at times twice, as it comes back: its cells are not measured again then.
    private static var lastMeasured: MeasuredCells?
    /// A larger table is measured anew each time, so that its cells do not stay in memory once its note is closed.
    private static let mostCellsRemembered = 4_000
    /// Counts the cells measured for this table, which leaves out those another table had measured.
    @ObservationIgnored private(set) var measuredCellCount = 0
    @ObservationIgnored private(set) var roomInHeader = CGSize.zero
    @ObservationIgnored private(set) var room = CGSize.zero
    @ObservationIgnored private var widestWidths: [CGFloat] = []
    @ObservationIgnored private var narrowestWidths: [CGFloat]?
    /// The last arrangements made, the newest last.
    @ObservationIgnored private var arrangements: [TableRowsArrangement] = []

    /// The rows made before it is known which can be seen, which it is in the same update (`makeFirstRows`). A long table that
    /// comes into view as a text is scrolled shows few of its rows, and a screenful made at once stopped the scroll.
    private static let rowsMadeAtFirst = 8
    /// The rows made where SwiftUI does not tell which part can be seen: about a screenful.
    private static let rowsMadeUnseen = 30
    /// The rows made at a time, so that a scroll makes some at each step rather than many at once.
    private static let rowsMadeTogether = 4
    /// The least height of rows with views above and below the visible part.
    private static let leastHeightBeside: CGFloat = 200

    // MARK: Cells

    /// Whether the cells are remembered for the table that takes the place of this one.
    @ObservationIgnored private let remembersItsCells: Bool

    init(remembersItsCells: Bool = true) { self.remembersItsCells = remembersItsCells }

    /// The least width each column of a table takes; nil where its cells could not be measured.
    func narrowestColumnWidths(of contents: [[AttributedSubstring]], contentMark: Int, in environment: EnvironmentValues) -> [CGFloat]? {
      let isMeasured = take(
        contents, contentMark: contentMark, environmentMark: AnyHashable(EnvironmentMark(environment)),
        measurer: TableCellMeasurer(style: environment.tableCellStyle, environment: environment), textEnvironment: environment.textEnvironment
      )
      return isMeasured ? narrowestColumnWidths() : nil
    }

    /// What the sizes of the cells depend on beside their texts.
    struct EnvironmentMark: Hashable {
      let text: TextEnvironmentValues
      let inlineStyle: InlineStyle
      let displayScale: CGFloat

      init(_ environment: EnvironmentValues) {
        text = environment.textEnvironment
        inlineStyle = environment.inlineStyle
        displayScale = environment.displayScale
      }
    }

    /// Takes the cells of the table and measures those it does not know. False when they cannot be measured.
    ///
    /// - Parameters:
    ///   - contentMark: Another number for other cells, so that the same are not compared.
    ///   - environmentMark: What the sizes of the cells depend on beside their texts.
    func take(
      _ contents: [[AttributedSubstring]], contentMark: Int, environmentMark: AnyHashable, measurer: TableCellMeasurer,
      textEnvironment: TextEnvironmentValues
    ) -> Bool {
      self.measurer = measurer
      let isSameEnvironment = environmentMark == self.environmentMark
      if isSameEnvironment, contentMark == self.contentMark { return true }
      if !isSameEnvironment {
        let measuredBefore = Self.lastMeasured.flatMap { last in last.environmentMark == environmentMark ? last : nil }
        knownHeaderCells = measuredBefore?.headerCells ?? [:]
        knownCells = measuredBefore?.cells ?? [:]
        roomInHeader = measurer.room(aroundCellsInHeader: true)
        room = measurer.room(aroundCellsInHeader: false)
      }
      var isMeasured = true
      measurements = contents.enumerated().map { row, cells in cells.map { cell in measurement(of: cell, row: row, in: textEnvironment) } }
      measuredCellCount += unmeasuredHeaderCells.count + unmeasuredCells.count
      isMeasured = answer(.sizeOnOneLine, inHeader: true, for: newCells(inHeader: true))
      isMeasured = answer(.sizeOnOneLine, inHeader: false, for: newCells(inHeader: false)) && isMeasured
      unmeasuredHeaderCells = []
      unmeasuredCells = []
      guard isMeasured else {
        // Nothing that was not measured may count as known the next time.
        knownHeaderCells = [:]
        knownCells = [:]
        self.contentMark = nil
        self.environmentMark = nil
        return false
      }
      forgetCellsThatLeft()
      if self.contents.isEmpty { tableBefore = Self.lastMeasured?.rows }
      if remembersItsCells, knownCells.count <= Self.mostCellsRemembered {
        Self.lastMeasured = MeasuredCells(environmentMark: environmentMark, headerCells: knownHeaderCells, cells: knownCells, rows: self)
      }

      self.contents = contents
      texts.take(contents, layoutDirection: textEnvironment.layoutDirection)
      self.contentMark = contentMark
      self.environmentMark = environmentMark
      revision += 1
      widestWidths = widths { cell in cell.sizeOnOneLine.width }
      narrowestWidths = nil
      arrangements = []
      placed = nil
      storedBuiltRows = (storedBuiltRows.isEmpty ? 0..<Self.rowsMadeAtFirst : storedBuiltRows).clamped(to: 0..<contents.count)
      return true
    }

    @ObservationIgnored private var unmeasuredHeaderCells: [TableCellMeasurement] = []
    @ObservationIgnored private var unmeasuredCells: [TableCellMeasurement] = []

    private func newCells(inHeader isInHeader: Bool) -> [TableCellMeasurement] { isInHeader ? unmeasuredHeaderCells : unmeasuredCells }

    private func measurement(of cell: AttributedSubstring, row: Int, in textEnvironment: TextEnvironmentValues) -> TableCellMeasurement {
      let content = cell.contentToMeasure
      if let known = row == 0 ? knownHeaderCells[content] : knownCells[content] { return known }
      let isStyled = if case .styled = content { true } else { false }
      let measurement = TableCellMeasurement(
        content: content, fitsAttachmentsToColumn: isStyled && cell.hasAttachmentsThatFitTheirWidth(in: textEnvironment)
      )
      if row == 0 {
        knownHeaderCells[content] = measurement
        unmeasuredHeaderCells.append(measurement)
      } else {
        knownCells[content] = measurement
        unmeasuredCells.append(measurement)
      }
      return measurement
    }

    private func answer(_ question: TableCellMeasurer.Question, inHeader isInHeader: Bool, for cells: [TableCellMeasurement]) -> Bool {
      measurer?.answer(question, for: cells, inHeader: isInHeader) ?? false
    }

    /// An edit leaves what the cell read before behind; it is let go once such cells outnumber the table's.
    private func forgetCellsThatLeft() {
      let cellCount = measurements.reduce(0) { count, cells in count + cells.count }
      guard knownCells.count > cellCount + 64 else { return }
      knownCells = [:]
      for cells in measurements.dropFirst() {
        for cell in cells { knownCells[cell.content] = cell }
      }
    }

    /// The width the cell leaves for its text, where the columns' widths are known already.
    func contentWidth(row: Int, column: Int) -> CGFloat? {
      guard let arrangement = placed ?? arrangements.last else { return nil }
      return (arrangement.columnWidths[column] - (row == 0 ? roomInHeader : room).width).rounded(.down)
    }

    func fitsAttachmentsToColumn(row: Int, column: Int) -> Bool { measurements[row][column].fitsAttachmentsToColumn }

    // MARK: Widths and heights

    /// The width of each column that holds the widest of its cells, rounded up to whole points as in `TableColumnsLayout`.
    private func widths(of cellWidth: (TableCellMeasurement) -> CGFloat) -> [CGFloat] {
      var widths = [CGFloat](repeating: 0, count: contents.first?.count ?? measurements.first?.count ?? 0)
      for (row, cells) in measurements.enumerated() {
        let roomBeside = row == 0 ? roomInHeader.width : room.width
        for (column, cell) in cells.enumerated() {
          let width = cellWidth(cell) + roomBeside
          if width > widths[column] { widths[column] = width }
        }
      }
      return widths.map { width in width.rounded(.up) }
    }

    /// The table laid out in `offeredWidth`; nil for the width it takes when nothing in it wraps.
    func arrangement(offeredWidth: CGFloat?, spacing: CGSize) -> TableRowsArrangement {
      let columnWidths = columnWidths(offeredWidth: offeredWidth, spacing: spacing.width)
      // Everything else follows from the columns' widths, which many offered widths share.
      if let known = arrangements.last(where: { known in known.columnWidths == columnWidths && known.spacing == spacing }) {
        return known
      }
      let arrangement = TableRowsArrangement(columnWidths: columnWidths, rowHeights: rowHeights(columnWidths: columnWidths), spacing: spacing)
      if arrangements.count == TableColumnsLayout.Cache.maximumArrangementCount { arrangements.removeFirst() }
      arrangements.append(arrangement)
      return arrangement
    }

    /// The arrangement of a table that was made `width` wide.
    func arrangement(ofWidth width: CGFloat, spacing: CGSize) -> TableRowsArrangement {
      arrangements.last { known in abs(known.width - width) < 0.01 && known.spacing == spacing }
        ?? placed ?? arrangement(offeredWidth: width, spacing: spacing)
    }

    private func columnWidths(offeredWidth: CGFloat?, spacing: CGFloat) -> [CGFloat] {
      guard let offeredWidth, offeredWidth.isFinite else { return widestWidths }
      let availableWidth = max(offeredWidth - spacing * CGFloat(widestWidths.count - 1), 0)
      guard availableWidth < widestWidths.reduce(0, +) else { return widestWidths }
      return TableColumnsLayout.columnWidths(
        narrowestWidths: narrowestColumnWidths(), widestWidths: widestWidths, availableWidth: availableWidth
      )
    }

    private func narrowestColumnWidths() -> [CGFloat] {
      if let narrowestWidths { return narrowestWidths }
      measureNarrowestWidths(inHeader: true)
      measureNarrowestWidths(inHeader: false)
      let widths = zip(widths { cell in cell.narrowestWidth ?? cell.sizeOnOneLine.width }, widestWidths).map { narrowest, widest in
        min(narrowest, widest)
      }
      narrowestWidths = widths
      return widths
    }

    private func measureNarrowestWidths(inHeader isInHeader: Bool) {
      let known = isInHeader ? knownHeaderCells : knownCells
      let cells = known.values.filter { cell in cell.narrowestWidth == nil && cell.canWrap }
      // A plain text is as narrow as its widest word, and many cells share their words, or have one that is a cell.
      var words: [TableCellMeasurement.Content: TableCellMeasurement] = [:]
      for cell in cells {
        for word in cell.plainWords where known[word] == nil && words[word] == nil {
          words[word] = TableCellMeasurement(content: word, fitsAttachmentsToColumn: false)
        }
      }
      guard answer(.sizeOnOneLine, inHeader: isInHeader, for: Array(words.values)) else { return }
      for cell in cells where !cell.plainWords.isEmpty {
        cell.takeNarrowestWidth(ofWords: cell.plainWords.lazy.compactMap { word in known[word] ?? words[word] })
      }
      _ = answer(.narrowestWidth, inHeader: isInHeader, for: cells.filter { cell in cell.narrowestWidth == nil })
    }

    private func rowHeights(columnWidths: [CGFloat]) -> [CGFloat] {
      var heights = [CGFloat](repeating: 0, count: measurements.count)
      for isInHeader in [true, false] {
        let room = isInHeader ? roomInHeader : room
        for (column, columnWidth) in columnWidths.enumerated() {
          let textWidth = columnWidth - room.width
          var cells: [ObjectIdentifier: TableCellMeasurement] = [:]
          for row in isInHeader ? measurements.prefix(1) : measurements.dropFirst() where row[column].height(in: textWidth) == nil {
            cells[ObjectIdentifier(row[column])] = row[column]
          }
          _ = answer(.height(width: textWidth), inHeader: isInHeader, for: Array(cells.values))
          // Taken now: a text that is in many columns forgets its height in the first when it is told of the last.
          for row in isInHeader ? measurements.indices.prefix(1) : measurements.indices.dropFirst() {
            let cell = measurements[row][column]
            heights[row] = max(heights[row], (cell.height(in: textWidth) ?? cell.sizeOnOneLine.height) + room.height)
          }
        }
      }
      return heights
    }

    // MARK: Rows with views

    /// The rows to make views of: those around the visible part, the header, the first other row with a text, which
    /// tells the text selection where the table is, but not `keptRow`, which is made elsewhere.
    func rowsToMake(except keptRow: Int?) -> [Int] {
      var rows = Set(builtRows)
      rows.insert(0)
      if let firstRow = texts.firstRowWithText { rows.insert(firstRow) }
      if let keptRow { rows.remove(keptRow) }
      return rows.filter(contents.indices.contains).sorted()
    }

    /// The rows were placed in `arrangement`.
    func wasPlaced(in arrangement: TableRowsArrangement) {
      texts.place(
        at: .init(
          columnMinX: arrangement.columnMinX, columnWidths: arrangement.columnWidths, rowMinY: arrangement.rowMinY,
          rowHeights: arrangement.rowHeights, room: room
        )
      )
      guard placed !== arrangement else { return }
      placed = arrangement
      // Other rows may lie in the visible part now.
      visibleArea?.updateSoon()
    }

    /// Takes the heights the views of rows have, where they are others than those measured, and has the table laid out
    /// again with them once the present layout is done.
    func correct(_ rowHeights: [Int: CGFloat], in arrangement: TableRowsArrangement) {
      let wrongHeights = rowHeights.filter { row, height in abs(arrangement.rowHeights[row] - height) > 0.01 }
      guard !wrongHeights.isEmpty else { return }
      Task { @MainActor in
        for (row, height) in wrongHeights where row < arrangement.rowHeights.count { arrangement.correct(height: height, ofRow: row) }
        correctionCount += 1
      }
    }

    /// The table has its place for the first time: makes the rows that can be seen, so that none is missing until the platform
    /// view behind the table tells of them. `scrollArea` is what the scroll view shows, in the table's coordinates; nil in a
    /// text view, whose scrolling SwiftUI does not know of. A table made again while its text scrolls is at first told of an area
    /// that holds all of it: it makes the rows of the table it takes the place of, until the platform view tells.
    func makeFirstRows(in scrollArea: CGRect?) {
      guard !hasFirstRows, let placed else { return }
      hasFirstRows = true
      if let scrollArea {
        guard scrollArea.minY > 0 || scrollArea.maxY < placed.size.height else { return makeRowsOfTableBefore() }
        let top = max(scrollArea.minY, 0), bottom = min(scrollArea.maxY, placed.size.height)
        showsPart(top < bottom ? top...bottom : nil)
      } else {
        makeRowsUnseen()
      }
    }

    /// Where the table takes the place of one that is still there, that one's rows are those that can be seen.
    private func makeRowsOfTableBefore() {
      guard let tableBefore, tableBefore.contents == contents else { return makeRowsUnseen() }
      if tableBefore.builtRows != builtRows { builtRows = tableBefore.builtRows }
    }

    private func makeRowsUnseen() {
      let rows = (0..<max(builtRows.upperBound, Self.rowsMadeUnseen)).clamped(to: 0..<contents.count)
      if rows != builtRows { builtRows = rows }
    }

    /// The part of the table from the first to the second edge can be seen; none of it, nil.
    func showsPart(_ part: ClosedRange<CGFloat>?) {
      guard let part, let placed else { return }
      let heightBeside = max((part.upperBound - part.lowerBound) / 2, Self.leastHeightBeside)
      let needed = placed.rows(from: part.lowerBound - heightBeside, to: part.upperBound + heightBeside)
      // Rows are kept a while longer than they are needed, so that a scroll back and forth makes none again.
      let kept = placed.rows(from: part.lowerBound - 2 * heightBeside, to: part.upperBound + 2 * heightBeside)
      var rows = needed
      if needed.lowerBound < builtRows.lowerBound || needed.upperBound > builtRows.upperBound {
        let lower = needed.lowerBound / Self.rowsMadeTogether * Self.rowsMadeTogether
        let upper = (needed.upperBound + Self.rowsMadeTogether - 1) / Self.rowsMadeTogether * Self.rowsMadeTogether
        rows = lower..<upper
      }
      if builtRows.overlaps(rows) {
        let keptRows = builtRows.clamped(to: kept)
        rows = min(rows.lowerBound, keptRows.lowerBound)..<max(rows.upperBound, keptRows.upperBound)
      }
      rows = rows.clamped(to: 0..<contents.count)
      if rows != builtRows { builtRows = rows }
    }
  }
}

extension StructuredText.TableCellMeasurement {
  /// The words of a plain text; none of a text with styles or attachments.
  fileprivate var plainWords: [Content] {
    guard case .plain(let string) = content else { return [] }
    return string.split { character in character == " " || character == "\t" }.map { word in .plain(String(word)) }
  }

  /// Whether the text may take less width than on one line.
  fileprivate var canWrap: Bool {
    switch content {
    case .plain(let string): string.contains { character in character == " " || character == "\t" }
    case .styled(let string): fitsAttachmentsToColumn || string.hasWordBreaks
    }
  }
}

extension AttributedSubstring {
  /// The text without its place in the table and the note, and as a plain string where it has nothing else to it.
  @MainActor fileprivate var contentToMeasure: StructuredText.TableCellMeasurement.Content {
    var runs = runs.makeIterator()
    guard let firstRun = runs.next() else { return .plain("") }
    if runs.next() == nil {
      var attributes = firstRun.attributes
      attributes.presentationIntent = nil
      attributes[TextBlockStartLineAttribute.self] = nil
      if attributes == AttributeContainer() { return .plain(String(characters)) }
    }
    var text = AttributedString(self)
    text.presentationIntent = nil
    text[TextBlockStartLineAttribute.self] = nil
    return .styled(text)
  }
}
