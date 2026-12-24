/**
 * File: MarkdownTable.swift
 * -------------------------
 * Layer: Core
 * Description: A Markdown table read from its source, and the edits of its rows, columns and cells.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 24/12/2026
 */

import Foundation

/// A Markdown table read from its source: the cells of every row with where each cell's
/// text is, and the column alignments. It is a read-only view for an editor; edits go
/// through `MarkdownTableEditing`, which changes the source text and nothing else.
///
/// Cells are split as GFM splits them: at every `|` that is not preceded by a backslash,
/// so a pipe inside a code span still splits unless it is escaped. One pipe at each end
/// of a line is optional. A row may have fewer or more cells than the header.
///
/// A `%%` comment is read as spaces, as the table drawn in Live Preview reads it, so the same
/// indexes name the same cells: a pipe in one separates nothing, and its line break stays a
/// line break. A comment in a cell is part of the cell's text, which the cell's editor holds;
/// one outside the cells, past a row's outer pipes, is no cell's and stays where it is.
public struct MarkdownTable: Equatable, Sendable {
    public enum ColumnAlignment: Equatable, Sendable { case none, left, center, right }

    /// One cell as written: its text between the pipes with surrounding spaces trimmed,
    /// escapes kept as written (`a \| b` stays `a \| b`).
    public struct Cell: Equatable, Sendable {
        public let source: String
        /// Where the trimmed text is in the table's source, UTF-16 (NSString) offsets.
        /// For an empty cell, a zero-length range where text typed into it would go.
        public let sourceRange: NSRange

        public init(source: String, sourceRange: NSRange) {
            self.source = source
            self.sourceRange = sourceRange
        }
    }

    /// Rows in display order: index 0 is the header, then the body rows. The delimiter row is not a row here.
    public let rows: [[Cell]]
    public let alignments: [ColumnAlignment]
    public var columnCount: Int { rows.first?.count ?? 0 }
    public var bodyRowCount: Int { max(rows.count - 1, 0) }

    /// Nil when `source` does not start with a header row over a delimiter row.
    ///
    /// Every non-blank line after the delimiter row is a body row; the table ends at the
    /// first blank line, and whatever follows is not part of it.
    public static func parse(_ source: String) -> MarkdownTable? {
        MarkdownTableLayout(source: source)?.table
    }

    /// Whether both tables have the same cells at the same places, wherever these are in their source.
    public func hasSameCells(as other: MarkdownTable) -> Bool {
        rows == other.rows || rows.map { row in row.map(\.source) } == other.rows.map { row in row.map(\.source) }
    }

    /// Where this table's row `row` is in `later`, the table after a change: at its place if the cells there are the same,
    /// otherwise at the nearest row with the same cells. Nil when no row has them. The cell in `changingColumn`, one being
    /// typed in, may differ.
    public func index(ofRow row: Int, in later: MarkdownTable, changingColumn: Int? = nil) -> Int? {
        guard rows.indices.contains(row) else { return nil }
        func isSame(_ laterRow: Int) -> Bool {
            let cells = rows[row], laterCells = later.rows[laterRow]
            return cells.count == laterCells.count && cells.indices.allSatisfy { column in
                column == changingColumn || cells[column].source == laterCells[column].source
            }
        }
        return later.rows.indices.filter(isSame).min { leftRow, rightRow in abs(leftRow - row) < abs(rightRow - row) }
    }
}

/// Edits of a table's source. Each takes the table's current source and returns the whole
/// edited source, or nil when the source is not a table or the index is out of range.
///
/// Every edit changes only the characters it has to: spacing, alignment padding, outer
/// pipes, indentation and line endings elsewhere stay as written. Where a pipe or a space
/// is needed to keep a cell that is empty at a line's edge readable by a GFM parser, the
/// edit adds it to that line only.
///
/// Rows shorter than the header: a cell a row does not have is treated as empty. Inserting
/// or removing a column leaves a row alone that does not reach the column, and moving
/// a column writes cells into a short row only when they have text.
public enum MarkdownTableEditing {
    /// `row` 0 is the header. A column past a short row's last cell adds the missing empty cells.
    /// The text is made safe for one cell: an unescaped `|` becomes `\|`, a line break becomes `<br>`.
    ///
    /// Replacing a cell with its own `editableText` leaves the source unchanged, so a `<br/>`
    /// that the editor showed as a line break is not rewritten as `<br>`. Clearing a cell that
    /// is the first or last of a line without outer pipes adds the pipe that keeps the empty
    /// cell a cell (a row `1 | 2` cleared at `1` becomes ` |  | 2`). Clearing a cell that does not
    /// exist changes nothing.
    public static func replacingCell(row: Int, column: Int, with text: String, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), row >= 0, row <= layout.bodyRowCount, column >= 0 else { return nil }
        let line = layout.rowLine(row)
        guard column < max(layout.columnCount, line.cells.count) else { return nil }
        if column < line.cells.count, text == editableText(ofCellSource: layout.text(in: line.cells[column].textRange)) {
            return source
        }
        return layout.applying(layout.replacements(settingCellTexts: [column: cellSafeText(text, writtenIn: column, of: line, layout: layout)], in: line))
    }

    /// Whether `replacingCell` with this text changes that cell's text alone. A `%%` in the text
    /// can pair with a marker in another cell, or leave one without its partner, so that the
    /// comments hide other pipes: the same row and column then name another cell, and an editor
    /// holding them would write over it.
    public static func keepsOtherCellsInPlace(writing text: String, row: Int, column: Int, in source: String) -> Bool {
        guard let written = replacingCell(row: row, column: column, with: text, in: source), written != source,
              let layout = MarkdownTableLayout(source: source) else { return true }
        let table = layout.table
        guard let writtenTable = MarkdownTable.parse(written), writtenTable.alignments == table.alignments else { return false }
        var expectedRows = table.rows.map { cells in cells.map(\.source) }
        expectedRows[row] += Array(repeating: "", count: max(column + 1 - expectedRows[row].count, 0))
        let safeText = cellSafeText(text, writtenIn: column, of: layout.rowLine(row), layout: layout)
        expectedRows[row][column] = safeText.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        return writtenTable.rows.map { cells in cells.map(\.source) } == expectedRows
    }

    /// Inserts an empty body row so that it becomes body row `bodyRowIndex` (0 = first body row;
    /// `bodyRowCount` appends). Header cannot be inserted before.
    ///
    /// The row has as many empty cells as the header, written `|  |` in a table without outer pipes
    /// too, as a line whose only text is one pipe is no row and ends the table; there a space goes before its first
    /// pipe, since Obsidian ends a table without outer pipes at a line that starts with one. It has the header's
    /// indentation and the table's line ending. Appended to a table whose last line has no line break, the break
    /// goes before the new row, so the source still ends without one.
    public static func insertingRow(atBodyIndex bodyRowIndex: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), bodyRowIndex >= 0, bodyRowIndex <= layout.bodyRowCount else { return nil }
        let header = layout.header
        let rowText = "|" + String(repeating: "  |", count: layout.columnCount)
        // Spaces only: a comment before the header's first pipe is not repeated in new rows.
        let indentation = Array(layout.units[header.contentRange.lowerBound..<header.trimmedRange.lowerBound].prefix(while: MarkdownTableUnit.isSpace))
        let needsNoSpaceFirst = header.hasLeadingPipe || !indentation.isEmpty
        let rowUnits = indentation + Array(((needsNoSpaceFirst ? "" : " ") + rowText).utf16)
        let replacement: MarkdownTableReplacement
        if bodyRowIndex < layout.bodyRowCount {
            let lineStart = layout.lines[bodyRowIndex + 2].contentRange.lowerBound
            replacement = MarkdownTableReplacement(range: lineStart..<lineStart, units: rowUnits + layout.lineEnding)
        } else if let lastLine = layout.lines.last, lastLine.endingRange.isEmpty {
            let sourceEnd = lastLine.contentRange.upperBound
            replacement = MarkdownTableReplacement(range: sourceEnd..<sourceEnd, units: layout.lineEnding + rowUnits)
        } else if let lastLine = layout.lines.last {
            let lineEnd = lastLine.endingRange.upperBound
            replacement = MarkdownTableReplacement(range: lineEnd..<lineEnd, units: rowUnits + layout.lineEnding)
        } else {
            return nil
        }
        return layout.applying([replacement])
    }

    /// Removes the body row with its line break. When it is the last line and has no line
    /// break, the break before it goes instead, so the source still ends without one.
    public static func removingRow(atBodyIndex bodyRowIndex: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), bodyRowIndex >= 0, bodyRowIndex < layout.bodyRowCount else { return nil }
        let line = layout.lines[bodyRowIndex + 2]
        if !line.endingRange.isEmpty {
            return layout.applying([MarkdownTableReplacement(range: line.contentRange.lowerBound..<line.endingRange.upperBound, units: [])])
        }
        let previousLine = layout.lines[bodyRowIndex + 1]
        return layout.applying([MarkdownTableReplacement(range: previousLine.contentRange.upperBound..<line.contentRange.upperBound, units: [])])
    }

    /// Swaps body row `bodyRowIndex` with its neighbour (offset -1 up, +1 down).
    ///
    /// A larger offset moves the row that far and shifts the rows between. Nil when the
    /// target is not a body row; an offset of 0 returns the source unchanged. The rows'
    /// text moves with their own indentation and trailing spaces, while each line break
    /// stays where it is, so the table's last line still ends as it did.
    public static func movingRow(atBodyIndex bodyRowIndex: Int, by offset: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), bodyRowIndex >= 0, bodyRowIndex < layout.bodyRowCount else { return nil }
        let targetIndex = bodyRowIndex + offset
        guard targetIndex >= 0, targetIndex < layout.bodyRowCount else { return nil }
        guard offset != 0 else { return source }
        let firstIndex = min(bodyRowIndex, targetIndex)
        let lastIndex = max(bodyRowIndex, targetIndex)
        var newOrder = Array(firstIndex...lastIndex)
        let movedRow = newOrder.remove(at: bodyRowIndex - firstIndex)
        newOrder.insert(movedRow, at: targetIndex - firstIndex)
        var replacements: [MarkdownTableReplacement] = []
        for (position, sourceRowIndex) in newOrder.enumerated() {
            let destinationLine = layout.lines[firstIndex + position + 2]
            let sourceLine = layout.lines[sourceRowIndex + 2]
            replacements.append(MarkdownTableReplacement(range: destinationLine.contentRange, units: Array(layout.units[sourceLine.contentRange])))
        }
        return layout.applying(replacements)
    }

    /// Inserts an empty column so that it becomes column `columnIndex` (`columnCount` appends).
    ///
    /// The header gets an empty cell and the delimiter row ` --- `; a body row gets an empty
    /// cell written with single spaces. A body row that ends before the column is left alone,
    /// since its missing cells already read as empty; one that ends right at it gets the cell
    /// only when it has a trailing pipe. Inserting before the first cell of a line
    /// without a leading pipe gives that line one. Appending to a header or delimiter row
    /// that has no trailing pipe adds a trailing pipe only to the header, where the empty
    /// cell needs it.
    public static func insertingColumn(at columnIndex: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), columnIndex >= 0, columnIndex <= layout.columnCount else { return nil }
        var replacements: [MarkdownTableReplacement] = []
        for (lineIndex, line) in layout.lines.enumerated() {
            let isDelimiterRow = lineIndex == 1
            let isRequired = lineIndex <= 1
            let cellText = isDelimiterRow ? "---" : ""
            if let replacement = insertionReplacement(cellText: cellText, atColumn: columnIndex, in: line, isRequired: isRequired) {
                replacements.append(replacement)
            }
        }
        return layout.applying(replacements)
    }

    /// Nil when it is the only column. A row without a cell at that column is left alone.
    public static func removingColumn(at columnIndex: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), columnIndex >= 0, columnIndex < layout.columnCount, layout.columnCount > 1 else { return nil }
        var replacements: [MarkdownTableReplacement] = []
        for line in layout.lines {
            if let replacement = removalReplacement(ofColumn: columnIndex, in: line) {
                replacements.append(replacement)
            }
        }
        return layout.applying(replacements)
    }

    /// Moves the column by `offset` places, shifting the columns between; nil when the target
    /// is outside the table, and an offset of 0 returns the source unchanged.
    ///
    /// Only the text of the cells moves. Each cell's padding and every pipe stay where they
    /// are, so an aligned table keeps its shape. A short row's missing cells move as empty
    /// cells.
    public static func movingColumn(at columnIndex: Int, by offset: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), columnIndex >= 0, columnIndex < layout.columnCount else { return nil }
        let targetIndex = columnIndex + offset
        guard targetIndex >= 0, targetIndex < layout.columnCount else { return nil }
        guard offset != 0 else { return source }
        let firstIndex = min(columnIndex, targetIndex)
        let lastIndex = max(columnIndex, targetIndex)
        var replacements: [MarkdownTableReplacement] = []
        for line in layout.lines {
            let oldTexts = (firstIndex...lastIndex).map { index in
                index < line.cells.count ? layout.text(in: line.cells[index].textRange) : ""
            }
            var newTexts = oldTexts
            let movedText = newTexts.remove(at: columnIndex - firstIndex)
            newTexts.insert(movedText, at: targetIndex - firstIndex)
            var changedTexts: [Int: String] = [:]
            for (position, newText) in newTexts.enumerated() where newText != oldTexts[position] {
                changedTexts[firstIndex + position] = newText
            }
            replacements += layout.replacements(settingCellTexts: changedTexts, in: line)
        }
        return layout.applying(replacements)
    }

    /// Rewrites only that delimiter cell, keeping its width where it can: `-----` becomes
    /// `:---:`, with at least three dashes besides the colons. A column that already has the
    /// alignment is left as written, whatever its dashes.
    public static func settingAlignment(_ alignment: MarkdownTable.ColumnAlignment, ofColumn columnIndex: Int, in source: String) -> String? {
        guard let layout = MarkdownTableLayout(source: source), columnIndex >= 0, columnIndex < layout.columnCount else { return nil }
        let delimiter = layout.delimiter
        var currentWidth = 0
        if columnIndex < delimiter.cells.count {
            let cellText = layout.text(in: delimiter.cells[columnIndex].textRange)
            guard delimiterAlignment(ofCellText: cellText) != alignment else { return source }
            currentWidth = delimiter.cells[columnIndex].textRange.count
        } else if alignment == .none {
            return source
        }
        let newText = delimiterCellText(for: alignment, width: currentWidth)
        return layout.applying(layout.replacements(settingCellTexts: [columnIndex: newText], in: delimiter))
    }

    /// The text to show in a cell's editor for `cell.source`: the source as written, except
    /// `<br>` (any case, `<br/>`, `<br />`) shown as a line break. `replacingCell` turns it back.
    public static func editableText(ofCellSource cellSource: String) -> String {
        let fullRange = NSRange(location: 0, length: (cellSource as NSString).length)
        return lineBreakTagPattern.stringByReplacingMatches(in: cellSource, range: fullRange, withTemplate: "\n")
    }

    // MARK: Cell text

    private static let lineBreakTagPattern = MarkdownTableEditingPattern.lineBreakTagPattern.compiled()

    /// Writes each line break, `\r\n` included, as one `<br>`, and escapes every pipe that is not
    /// already escaped (a pipe after a backslash, as the parser reads it). A pipe in a `%%` comment
    /// separates nothing and stays as it is written; which comment is read with the text in its
    /// place, since its markers can pair with others in the table instead of with each other.
    private static func cellSafeText(_ text: String, writtenIn column: Int, of line: MarkdownTableLineLayout, layout: MarkdownTableLayout) -> String {
        var oneLineUnits: [UInt16] = []
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            let unit = units[index]
            if unit == MarkdownTableUnit.carriageReturn || unit == MarkdownTableUnit.lineFeed {
                if unit == MarkdownTableUnit.carriageReturn, index + 1 < units.count, units[index + 1] == MarkdownTableUnit.lineFeed {
                    index += 1
                }
                oneLineUnits.append(contentsOf: Array("<br>".utf16))
            } else {
                oneLineUnits.append(unit)
            }
            index += 1
        }
        guard oneLineUnits.contains(MarkdownTableUnit.pipe) else { return String(decoding: oneLineUnits, as: UTF16.self) }
        let place = column < line.cells.count ? line.cells[column].textRange : line.trimmedRange.upperBound..<line.trimmedRange.upperBound
        let written = Array(layout.units[..<place.lowerBound]) + oneLineUnits + Array(layout.units[place.upperBound...])
        let commentRanges = ObsidianComments.commentRanges(in: String(decoding: written, as: UTF16.self))
        var safeUnits: [UInt16] = []
        for (offset, unit) in oneLineUnits.enumerated() {
            if unit == MarkdownTableUnit.pipe, safeUnits.last != MarkdownTableUnit.backslash,
               !commentRanges.contains(where: { commentRange in NSLocationInRange(place.lowerBound + offset, commentRange) }) {
                safeUnits.append(MarkdownTableUnit.backslash)
            }
            safeUnits.append(unit)
        }
        return String(decoding: safeUnits, as: UTF16.self)
    }

    // MARK: Delimiter cells

    fileprivate static func delimiterAlignment(ofCellText cellText: String) -> MarkdownTable.ColumnAlignment {
        let startsWithColon = cellText.hasPrefix(":")
        let endsWithColon = cellText.count > 1 && cellText.hasSuffix(":")
        switch (startsWithColon, endsWithColon) {
        case (true, true): return .center
        case (true, false): return .left
        case (false, true): return .right
        case (false, false): return .none
        }
    }

    private static func delimiterCellText(for alignment: MarkdownTable.ColumnAlignment, width: Int) -> String {
        let leadingColon = alignment == .left || alignment == .center
        let trailingColon = alignment == .right || alignment == .center
        let colonCount = (leadingColon ? 1 : 0) + (trailingColon ? 1 : 0)
        let dashCount = max(minimumDelimiterDashCount, width - colonCount)
        return (leadingColon ? ":" : "") + String(repeating: "-", count: dashCount) + (trailingColon ? ":" : "")
    }

    /// GFM needs at least one dash; three is what editors write and what Obsidian shows.
    private static let minimumDelimiterDashCount = 3

    // MARK: Column edits

    static func insertionReplacement(cellText: String, atColumn columnIndex: Int, in line: MarkdownTableLineLayout, isRequired: Bool) -> MarkdownTableReplacement? {
        let cellUnits = Array(cellText.utf16)
        if columnIndex < line.cells.count {
            if columnIndex == 0, !line.hasLeadingPipe {
                // An empty first cell can only be written after a leading pipe.
                let location = line.trimmedRange.lowerBound
                return MarkdownTableReplacement(range: location..<location, units: Array("| ".utf16) + cellUnits + Array(" | ".utf16))
            }
            let cell = line.cells[columnIndex], location = cell.segmentRange.lowerBound
            // `| %%note%%` reads as a lone pipe: the pipe written here would close the new cell and leave none for the line's own.
            let closing = cell.isEmpty && !cell.isFollowedByPipe ? " | |" : " |"
            return MarkdownTableReplacement(range: location..<location, units: [MarkdownTableUnit.space] + cellUnits + Array(closing.utf16))
        }
        guard columnIndex == line.cells.count || isRequired else { return nil }
        let location = line.trimmedRange.upperBound
        if line.hasTrailingPipe {
            return MarkdownTableReplacement(range: location..<location, units: [MarkdownTableUnit.space] + cellUnits + Array(" |".utf16))
        }
        guard isRequired else { return nil }
        // Trailing spaces are not part of a line, so an empty cell at the end needs its own closing pipe.
        let appended = cellUnits.isEmpty ? " |  |" : " | " + cellText + (ObsidianComments.isAll(of: cellText) ? " |" : "")
        return MarkdownTableReplacement(range: location..<location, units: Array(appended.utf16))
    }

    private static func removalReplacement(ofColumn columnIndex: Int, in line: MarkdownTableLineLayout) -> MarkdownTableReplacement? {
        guard columnIndex < line.cells.count else { return nil }
        let cell = line.cells[columnIndex]
        guard line.cells.count > 1 else {
            // The row's only cell goes: one empty cell stays, as a lone pipe is no row and ends the table.
            return MarkdownTableReplacement(range: line.trimmedRange, units: Array("| |".utf16))
        }
        if line.cells.count == 2, !line.hasLeadingPipe, !line.hasTrailingPipe {
            // `a | b` holds the line's only pipe, which stays as an outer one: without a pipe the header
            // over its dashes would be a heading, and a row plain text.
            let stayingText = line.cells[1 - columnIndex].textRange
            return columnIndex == 0
                ? MarkdownTableReplacement(range: line.trimmedRange.lowerBound..<stayingText.lowerBound, units: Array("| ".utf16))
                : MarkdownTableReplacement(range: stayingText.upperBound..<cell.segmentRange.upperBound, units: Array(" |".utf16))
        }
        if cell.isFollowedByPipe {
            if columnIndex == 0, !line.hasLeadingPipe {
                let nextCell = line.cells[1]
                if nextCell.isEmpty || nextCell.isOnlyComments {
                    // The pipe stays and becomes the leading pipe, which keeps the next cell empty, or a cell at all.
                    return MarkdownTableReplacement(range: cell.segmentRange, units: [])
                }
                return MarkdownTableReplacement(range: line.trimmedRange.lowerBound..<nextCell.textRange.lowerBound, units: [])
            }
            return MarkdownTableReplacement(range: cell.segmentRange.lowerBound..<(cell.segmentRange.upperBound + 1), units: [])
        }
        let previousCell = line.cells[columnIndex - 1]
        if previousCell.isEmpty || previousCell.isOnlyComments {
            // The pipe before stays as the closing pipe so the cell before is not lost.
            return MarkdownTableReplacement(range: cell.segmentRange, units: [])
        }
        return MarkdownTableReplacement(range: previousCell.textRange.upperBound..<cell.segmentRange.upperBound, units: [])
    }
}

// MARK: - Source layout

/// The table syntax's UTF-16 units; internal so the edits in `MarkdownTableCopyingAndSorting.swift` read the same layout.
enum MarkdownTableUnit {
    static let pipe = UInt16(UInt8(ascii: "|"))
    static let backslash = UInt16(UInt8(ascii: "\\"))
    static let space = UInt16(UInt8(ascii: " "))
    static let tab = UInt16(UInt8(ascii: "\t"))
    static let lineFeed = UInt16(UInt8(ascii: "\n"))
    static let carriageReturn = UInt16(UInt8(ascii: "\r"))

    static func isSpace(_ unit: UInt16) -> Bool { unit == space || unit == tab }
}

/// A change to the source, in UTF-16 offsets of the source as it was before any change.
struct MarkdownTableReplacement {
    let range: Range<Int>
    let units: [UInt16]
}

struct MarkdownTableCellLayout {
    /// Everything between the pipes around the cell, spaces included.
    let segmentRange: Range<Int>
    /// The trimmed text. For an empty cell, an empty range where text typed into it goes:
    /// after the first space when there is one, so `|   |` becomes `| text  |`.
    let textRange: Range<Int>
    /// Whether a pipe ends the cell, which the last cell of a line has only with a trailing pipe.
    let isFollowedByPipe: Bool
    /// Whether the text is `%%` comments alone. At a line's edge such a cell is one only between two pipes, as an
    /// empty cell is.
    let isOnlyComments: Bool

    var isEmpty: Bool { textRange.isEmpty }
}

struct MarkdownTableLineLayout {
    /// The line without its line break: indentation, text and trailing spaces.
    let contentRange: Range<Int>
    let endingRange: Range<Int>
    /// The line without indentation and trailing spaces, outer pipes included.
    let trimmedRange: Range<Int>
    let hasLeadingPipe: Bool
    let hasTrailingPipe: Bool
    let cells: [MarkdownTableCellLayout]

    /// Nil for a blank line, which ends a table.
    /// - Parameters:
    ///   - units: The source with its comments read as spaces, which says where the line's text and cells are.
    ///   - written: The source as it is.
    ///   - keepsCommentsInCells: Whether a cell's text reaches to a comment at its ends. A delimiter row's does
    ///     not: its text is rewritten as a whole by a change of alignment, which leaves the comment.
    static func make(units: [UInt16], written: [UInt16], keepsCommentsInCells: Bool = true,
                     contentRange: Range<Int>, endingRange: Range<Int>) -> MarkdownTableLineLayout? {
        var trimmedStart = contentRange.lowerBound
        var trimmedEnd = contentRange.upperBound
        while trimmedStart < trimmedEnd, MarkdownTableUnit.isSpace(units[trimmedStart]) { trimmedStart += 1 }
        guard trimmedStart < trimmedEnd else { return nil }
        while MarkdownTableUnit.isSpace(units[trimmedEnd - 1]) { trimmedEnd -= 1 }

        func isSeparatingPipe(at location: Int) -> Bool {
            units[location] == MarkdownTableUnit.pipe && !(location > trimmedStart && units[location - 1] == MarkdownTableUnit.backslash)
        }
        let hasLeadingPipe = units[trimmedStart] == MarkdownTableUnit.pipe
        let cellsStart = hasLeadingPipe ? trimmedStart + 1 : trimmedStart
        var cellsEnd = trimmedEnd
        var hasTrailingPipe = false
        if cellsEnd > cellsStart, isSeparatingPipe(at: cellsEnd - 1) {
            hasTrailingPipe = true
            cellsEnd -= 1
        }

        var cells: [MarkdownTableCellLayout] = []
        var segmentStart = cellsStart
        var location = cellsStart
        while location <= cellsEnd {
            if location == cellsEnd || isSeparatingPipe(at: location) {
                let isLastCell = location == cellsEnd
                cells.append(cellLayout(units: keepsCommentsInCells ? written : units, written: written, segmentRange: segmentStart..<location,
                                        isFollowedByPipe: !isLastCell || hasTrailingPipe,
                                        isBlankWithoutComments: units[segmentStart..<location].allSatisfy(MarkdownTableUnit.isSpace)))
                segmentStart = location + 1
            }
            location += 1
        }
        return MarkdownTableLineLayout(
            contentRange: contentRange, endingRange: endingRange, trimmedRange: trimmedStart..<trimmedEnd,
            hasLeadingPipe: hasLeadingPipe, hasTrailingPipe: hasTrailingPipe, cells: cells)
    }

    private static func cellLayout(units: [UInt16], written: [UInt16], segmentRange: Range<Int>, isFollowedByPipe: Bool,
                                   isBlankWithoutComments: Bool) -> MarkdownTableCellLayout {
        var textStart = segmentRange.lowerBound
        var textEnd = segmentRange.upperBound
        while textStart < textEnd, MarkdownTableUnit.isSpace(units[textStart]) { textStart += 1 }
        guard textStart < textEnd else {
            // Never inside a comment that a delimiter cell starts with.
            let startsWithSpace = !segmentRange.isEmpty && MarkdownTableUnit.isSpace(written[segmentRange.lowerBound])
            let insertionPoint = startsWithSpace ? segmentRange.lowerBound + 1 : segmentRange.lowerBound
            return MarkdownTableCellLayout(segmentRange: segmentRange, textRange: insertionPoint..<insertionPoint, isFollowedByPipe: isFollowedByPipe,
                                           isOnlyComments: false)
        }
        while MarkdownTableUnit.isSpace(units[textEnd - 1]) { textEnd -= 1 }
        return MarkdownTableCellLayout(segmentRange: segmentRange, textRange: textStart..<textEnd, isFollowedByPipe: isFollowedByPipe,
                                       isOnlyComments: isBlankWithoutComments)
    }
}

/// A table's source split into lines and cells, as UTF-16 units so every position is exact.
struct MarkdownTableLayout {
    let units: [UInt16]
    /// The header, the delimiter row, then the body rows.
    let lines: [MarkdownTableLineLayout]
    /// The header's line break, which new rows use.
    let lineEnding: [UInt16]

    var header: MarkdownTableLineLayout { lines[0] }
    var delimiter: MarkdownTableLineLayout { lines[1] }
    var columnCount: Int { lines[0].cells.count }
    var bodyRowCount: Int { lines.count - 2 }

    /// Row 0 is the header; the delimiter row is not a row.
    func rowLine(_ row: Int) -> MarkdownTableLineLayout {
        row == 0 ? lines[0] : lines[row + 1]
    }

    func text(in range: Range<Int>) -> String {
        String(decoding: units[range], as: UTF16.self)
    }

    init?(source: String) {
        let units = Array(source.utf16)
        let structure = Self.unitsWithCommentsReadAsSpaces(units, of: source)
        var rawLines: [(content: Range<Int>, ending: Range<Int>)] = []
        var lineStart = 0
        while lineStart < units.count {
            var contentEnd = lineStart
            while contentEnd < units.count, units[contentEnd] != MarkdownTableUnit.lineFeed, units[contentEnd] != MarkdownTableUnit.carriageReturn {
                contentEnd += 1
            }
            var endingEnd = contentEnd
            if contentEnd < units.count {
                endingEnd += 1
                if units[contentEnd] == MarkdownTableUnit.carriageReturn, endingEnd < units.count, units[endingEnd] == MarkdownTableUnit.lineFeed {
                    endingEnd += 1
                }
            }
            rawLines.append((lineStart..<contentEnd, contentEnd..<endingEnd))
            lineStart = endingEnd
        }
        guard rawLines.count >= 2,
              let header = MarkdownTableLineLayout.make(units: structure, written: units, contentRange: rawLines[0].content, endingRange: rawLines[0].ending),
              let delimiter = MarkdownTableLineLayout.make(units: structure, written: units, keepsCommentsInCells: false,
                                                           contentRange: rawLines[1].content, endingRange: rawLines[1].ending),
              MarkdownTableSyntax.startsTable(trimmedHeaderUnits: structure[header.trimmedRange], trimmedDelimiterUnits: structure[delimiter.trimmedRange])
        else { return nil }
        var lines = [header, delimiter]
        for rawLine in rawLines.dropFirst(2) {
            guard let line = MarkdownTableLineLayout.make(units: structure, written: units, contentRange: rawLine.content,
                                                          endingRange: rawLine.ending) else { break }
            lines.append(line)
        }
        self.units = units
        self.lines = lines
        self.lineEnding = Array(units[header.endingRange])
    }

    /// `units` with each `%%` comment written over by spaces, its line breaks kept.
    private static func unitsWithCommentsReadAsSpaces(_ units: [UInt16], of source: String) -> [UInt16] {
        var structure = units
        for commentRange in ObsidianComments.commentRanges(in: source) {
            for location in commentRange.location..<NSMaxRange(commentRange)
            where units[location] != MarkdownTableUnit.lineFeed && units[location] != MarkdownTableUnit.carriageReturn {
                structure[location] = MarkdownTableUnit.space
            }
        }
        return structure
    }

    var table: MarkdownTable {
        let rows = (0..<(bodyRowCount + 1)).map { row in
            rowLine(row).cells.map { cell in
                MarkdownTable.Cell(
                    source: text(in: cell.textRange),
                    sourceRange: NSRange(location: cell.textRange.lowerBound, length: cell.textRange.count))
            }
        }
        let alignments = (0..<columnCount).map { column -> MarkdownTable.ColumnAlignment in
            guard column < delimiter.cells.count else { return .none }
            return MarkdownTableEditing.delimiterAlignment(ofCellText: text(in: delimiter.cells[column].textRange))
        }
        return MarkdownTable(rows: rows, alignments: alignments)
    }

    /// The source with the replacements made. They must not overlap. Where two start at the
    /// same place, the one given first ends up first.
    func applying(_ replacements: [MarkdownTableReplacement]) -> String {
        var editedUnits = units
        let orderedReplacements = replacements.enumerated().sorted { first, second in
            if first.element.range.lowerBound != second.element.range.lowerBound {
                return first.element.range.lowerBound > second.element.range.lowerBound
            }
            return first.offset > second.offset
        }
        for (_, replacement) in orderedReplacements {
            editedUnits.replaceSubrange(replacement.range, with: replacement.units)
        }
        let edited = String(decoding: editedUnits, as: UTF16.self)
        return lines.allSatisfy(\.hasLeadingPipe) ? edited : givingLinesThePipesTheyNeed(in: edited)
    }

    /// A line without a leading pipe whose first cell is `- milk`, `# 1` or `> said` is a list item, a heading or a
    /// quote, which ends the table: a line this edit wrote so gets a leading pipe.
    ///
    /// A header this edit gives a pipe at one end, so or to keep an empty cell, gets both and so do its dashes: Obsidian's
    /// editor draws a table whose header starts or ends with a pipe only when both lines start and end with one. The rows
    /// then need a leading pipe, there and in Live Preview. An indented header keeps to the leading pipe, which Obsidian reads.
    /// A header this edit ends in an escaped pipe gets both as well, as the editor sees a pipe at that end.
    private func givingLinesThePipesTheyNeed(in edited: String) -> String {
        guard let layout = MarkdownTableLayout(source: edited) else { return edited }
        let rowsBefore = Set(lines.dropFirst().map { line in text(in: line.contentRange) })
        func isWrittenNow(_ lineIndex: Int) -> Bool {
            let lineText = layout.text(in: layout.lines[lineIndex].contentRange)
            return lineIndex == 0 ? lineText != text(in: header.contentRange) : !rowsBefore.contains(lineText)
        }
        func startsBlockWrittenNow(_ lineIndex: Int) -> Bool {
            let line = layout.lines[lineIndex]
            return !line.hasLeadingPipe && isWrittenNow(lineIndex) && MarkdownTableSyntax.startsAnotherBlock(layout.text(in: line.contentRange))
        }
        func isIndented(_ line: MarkdownTableLineLayout) -> Bool { line.trimmedRange.lowerBound > line.contentRange.lowerBound }
        let headerGetsLeadingPipe = !header.hasLeadingPipe && (layout.header.hasLeadingPipe || startsBlockWrittenNow(0))
        let headerGetsBothPipes = !isIndented(layout.header) && !header.hasLeadingPipe
            && (headerGetsLeadingPipe || layout.header.hasTrailingPipe && !header.hasTrailingPipe
                || isWrittenNow(0) && !layout.header.hasTrailingPipe && layout.units[layout.header.trimmedRange.upperBound - 1] == MarkdownTableUnit.pipe)
        let rowsGetLeadingPipe = headerGetsLeadingPipe || headerGetsBothPipes
        let headerHasLeadingPipe = header.hasLeadingPipe || rowsGetLeadingPipe
        var units = layout.units
        for (lineIndex, line) in layout.lines.enumerated().reversed() {
            let isHeaderOrDashes = lineIndex <= 1
            if isHeaderOrDashes, headerGetsBothPipes, !line.hasTrailingPipe {
                units.insert(contentsOf: Array(" |".utf16), at: line.trimmedRange.upperBound)
            }
            if lineIndex == 1, !headerGetsBothPipes, startsBlockWrittenNow(lineIndex) {
                // `- | --` is a list item, and Obsidian takes no pipe before the dashes of a header without one: three dashes.
                units.insert(contentsOf: Array("--".utf16), at: line.trimmedRange.lowerBound)
                continue
            }
            let needsLeadingPipe = !line.hasLeadingPipe && (startsBlockWrittenNow(lineIndex) || (isHeaderOrDashes ? headerGetsBothPipes : rowsGetLeadingPipe))
            // Obsidian ends a table whose header has no leading pipe at a line that starts with one: a space goes first.
            let needsSpace = !headerHasLeadingPipe && !isIndented(line) && (needsLeadingPipe || line.hasLeadingPipe && isWrittenNow(lineIndex))
            units.insert(contentsOf: Array(((needsSpace ? " " : "") + (needsLeadingPipe ? "| " : "")).utf16), at: line.trimmedRange.lowerBound)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// The edits that make cell `column` of `line` read as each given text, for the columns
    /// in `newTexts`. The texts are written as given; a cell already reading as its text is
    /// not touched. Columns past the line's last cell are added, with empty cells between,
    /// unless every text beyond the line is empty.
    func replacements(settingCellTexts newTexts: [Int: String], in line: MarkdownTableLineLayout) -> [MarkdownTableReplacement] {
        var replacements: [MarkdownTableReplacement] = []
        let columns = newTexts.keys.sorted()
        let lastColumnWithText = columns.last { column in column >= line.cells.count && !MarkdownTableLayout.isBlank(newTexts[column] ?? "") }
        for column in columns where column < line.cells.count {
            if let replacement = replacement(settingCellAt: column, toText: newTexts[column] ?? "", in: line,
                                             isFollowedByAddedCell: lastColumnWithText != nil) {
                replacements.append(replacement)
            }
        }
        if let lastColumnWithText {
            let appendedTexts = (line.cells.count...lastColumnWithText).map { column in newTexts[column] ?? "" }
            let closingPipe = !line.hasTrailingPipe && ObsidianComments.isAll(of: appendedTexts.last ?? "") ? " |" : ""
            let appended = appendedTexts.map { appendedText in
                line.hasTrailingPipe ? " " + appendedText + " |" : " | " + appendedText
            }.joined() + closingPipe
            let location = line.trimmedRange.upperBound
            replacements.append(MarkdownTableReplacement(range: location..<location, units: Array(appended.utf16)))
        }
        return replacements
    }

    private static func isBlank(_ text: String) -> Bool {
        text.utf16.allSatisfy { MarkdownTableUnit.isSpace($0) }
    }

    /// - Parameter isFollowedByAddedCell: Whether the same edit adds a cell after the line's last one, whose pipe closes that one.
    private func replacement(settingCellAt column: Int, toText newText: String, in line: MarkdownTableLineLayout,
                             isFollowedByAddedCell: Bool) -> MarkdownTableReplacement? {
        let cell = line.cells[column]
        // Without a pipe before it, a space first would indent the line: no table in a callout, and code from four on.
        let writtenText = column == 0 && !line.hasLeadingPipe ? String(newText.drop { character in character == " " || character == "\t" }) : newText
        let text = MarkdownTableLayout.isBlank(writtenText) ? "" : writtenText
        guard text != self.text(in: cell.textRange) else { return nil }
        guard !text.isEmpty else {
            return clearingReplacement(ofCellAt: column, in: line, isFollowedByAddedCell: isFollowedByAddedCell)
        }
        var textUnits = Array(text.utf16)
        // The only pipe of `a \| b` goes with its text: without one the line ends the table.
        let losesOnlyPipe = line.cells.count == 1 && !line.hasLeadingPipe && !textUnits.contains(MarkdownTableUnit.pipe)
        let isOnlyComments = ObsidianComments.isAll(of: text)
        if isOnlyComments, column == 0, !line.hasLeadingPipe { textUnits.insert(contentsOf: Array("| ".utf16), at: 0) }
        if isOnlyComments || losesOnlyPipe, column == line.cells.count - 1, !line.hasTrailingPipe, !isFollowedByAddedCell { textUnits += Array(" |".utf16) }
        let isFollowedByPipeWithoutSpace = cell.textRange.upperBound < units.count && units[cell.textRange.upperBound] == MarkdownTableUnit.pipe
        if !cell.isEmpty {
            // A backslash right before a pipe would escape it.
            let needsClosingSpace = textUnits.last == MarkdownTableUnit.backslash && isFollowedByPipeWithoutSpace
            return MarkdownTableReplacement(range: cell.textRange, units: textUnits + (needsClosingSpace ? [MarkdownTableUnit.space] : []))
        }
        let closingSpace: [UInt16] = cell.isFollowedByPipe ? [MarkdownTableUnit.space] : []
        switch cell.segmentRange.count {
        case 0:
            // `||` gets a space on each side, so the text stays readable.
            return MarkdownTableReplacement(range: cell.textRange, units: [MarkdownTableUnit.space] + textUnits + closingSpace)
        case 1:
            return MarkdownTableReplacement(range: cell.textRange, units: textUnits + closingSpace)
        default:
            return MarkdownTableReplacement(range: cell.textRange, units: textUnits)
        }
    }

    /// Empties a cell with text. At a line's edge without an outer pipe, the pipe that
    /// the empty cell needs to stay a cell is written in its place.
    private func clearingReplacement(ofCellAt column: Int, in line: MarkdownTableLineLayout, isFollowedByAddedCell: Bool) -> MarkdownTableReplacement {
        let cell = line.cells[column]
        let needsLeadingPipe = column == 0 && !line.hasLeadingPipe
        let needsTrailingPipe = column == line.cells.count - 1 && !line.hasTrailingPipe && !isFollowedByAddedCell
        var clearedUnits: [UInt16] = []
        if needsLeadingPipe {
            clearedUnits += [MarkdownTableUnit.pipe, MarkdownTableUnit.space]
        }
        if needsTrailingPipe {
            let hasSpaceBefore = needsLeadingPipe || cell.textRange.lowerBound > cell.segmentRange.lowerBound
            clearedUnits += hasSpaceBefore ? [MarkdownTableUnit.pipe] : [MarkdownTableUnit.space, MarkdownTableUnit.pipe]
        }
        // Obsidian's editor takes `|a||` for no table's header.
        if clearedUnits.isEmpty, cell.textRange == cell.segmentRange, line.contentRange == header.contentRange { clearedUnits = [MarkdownTableUnit.space] }
        return MarkdownTableReplacement(range: cell.textRange, units: clearedUnits)
    }
}

/// The constant patterns of `MarkdownTableEditing`; `StaticPatternTests` compiles every case.
enum MarkdownTableEditingPattern: String, StaticPatternSet {
    case lineBreakTagPattern = #"<br[ \t]*/?>"#

    var options: NSRegularExpression.Options {
        switch self {
        case .lineBreakTagPattern: [.caseInsensitive]
        }
    }
}
