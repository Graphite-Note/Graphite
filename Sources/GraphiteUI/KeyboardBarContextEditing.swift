/**
 * File: KeyboardBarContextEditing.swift
 * -------------------------------------
 * Layer: UI
 * Description: The edits of the keyboard bar's context button: a table's row and column commands for the cell the
 *              cursor is in, as its source is written, and Remove Link for the link at the cursor.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore

/// The table whose source holds the cursor: its lines, the parsed table and the cell the cursor is in.
struct KeyboardBarTableContext {
    let blockRange: NSRange
    let table: MarkdownTable
    let position: TableCellPosition

    /// The cell at `location` when its line belongs to a block of lines that start with `|` and read as a table.
    /// With a cache, a table whose source has not changed since it was last read is not parsed again.
    static func cell(at location: Int, in text: NSString, cache: KeyboardBarTableContextCache? = nil) -> KeyboardBarTableContext? {
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        guard isTableLine(lineRange, in: text) else { return nil }
        let blockRange = tableBlockRange(around: lineRange, in: text)
        let blockSource = text.substring(with: blockRange)
        guard let table = cache?.table(for: blockSource) ?? MarkdownTable.parse(blockSource), table.columnCount > 0 else { return nil }
        cache?.remember(table, for: blockSource)
        // Counted as the text finds its lines: a Windows line break is one character to Swift, and not "\n".
        var lineIndex = 0
        var lineStart = blockRange.location
        while lineStart < lineRange.location {
            lineStart = NSMaxRange(text.lineRange(for: NSRange(location: lineStart, length: 0)))
            lineIndex += 1
        }
        // Line 0 is the header, line 1 the delimiter row (taken as the header), then one row per line.
        let row = min(max(lineIndex - 1, 0), table.rows.count - 1)
        let column = min(max(separatorCount(before: location, in: text, lineRange: lineRange) - 1, 0), table.columnCount - 1)
        return KeyboardBarTableContext(blockRange: blockRange, table: table, position: TableCellPosition(row: row, column: column))
    }

    /// The lines around `lineRange` that start with `|`, without the line break after the last, as the table editor writes it.
    private static func tableBlockRange(around lineRange: NSRange, in text: NSString) -> NSRange {
        var blockStart = lineRange.location
        while blockStart > 0 {
            let previousLine = text.lineRange(for: NSRange(location: blockStart - 1, length: 0))
            guard isTableLine(previousLine, in: text) else { break }
            blockStart = previousLine.location
        }
        var blockEnd = NSMaxRange(lineRange)
        while blockEnd < text.length {
            let nextLine = text.lineRange(for: NSRange(location: blockEnd, length: 0))
            guard isTableLine(nextLine, in: text) else { break }
            blockEnd = NSMaxRange(nextLine)
        }
        var blockRange = NSRange(location: blockStart, length: blockEnd - blockStart)
        while blockRange.length > 0, [0x0A, 0x0D].contains(text.character(at: NSMaxRange(blockRange) - 1)) { blockRange.length -= 1 }
        return blockRange
    }

    /// The command's edit of the table, the cursor in the cell the command leaves it in, so the same command given again
    /// goes on with the same row or column.
    func edit(_ command: TableCellCommand, selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard command.isAvailable(at: position, in: table),
              let newSource = command.edit(at: position, in: table)(text.substring(with: blockRange)) else { return nil }
        let editedCell = command.cellEdited(after: position)
        let editedRows = MarkdownTable.parse(newSource)?.rows ?? []
        let editedRow = editedRows.indices.contains(editedCell.row) ? editedRows[editedCell.row] : []
        let cursorInTable = editedRow.indices.contains(editedCell.column) ? editedRow[editedCell.column].sourceRange.location
            : min(selection.location - blockRange.location, (newSource as NSString).length)
        return MarkdownTextEdit(range: blockRange, replacement: newSource, selectionAfter: NSRange(location: blockRange.location + cursorInTable, length: 0))
    }

    private static func isTableLine(_ lineRange: NSRange, in text: NSString) -> Bool {
        var index = lineRange.location
        while index < NSMaxRange(lineRange), [0x20, 0x09].contains(text.character(at: index)) { index += 1 }
        return index < NSMaxRange(lineRange) && text.character(at: index) == 0x7C
    }

    /// The `|` written before `location` on its line, escaped ones (`\|`) left out.
    private static func separatorCount(before location: Int, in text: NSString, lineRange: NSRange) -> Int {
        let before = Array(text.substring(with: NSRange(location: lineRange.location, length: location - lineRange.location)).utf16)
        var count = 0
        for (index, character) in before.enumerated() where character == 0x7C && (index == 0 || before[index - 1] != 0x5C) { count += 1 }
        return count
    }
}

extension MarkdownEditing {
    /// The edit of a context command at the cursor: a table command for the cell the cursor is in,
    /// or Remove Link, which keeps the words a link shows and drops its markup.
    static func contextEdit(for command: EditorCommand, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        switch command {
        case .tableCell(let tableCommand):
            return KeyboardBarTableContext.cell(at: selection.location, in: text)?.edit(tableCommand, selection: selection, in: text)
        case .removeLink:
            return removingLink(at: selection.location, in: text)
        case .undo, .redo, .heading, .wrap, .bulletList, .numberedList, .task, .indent, .outdent, .moveLinesUp, .moveLinesDown,
             .lineBreakInItem, .insertWikilink, .insertTag, .insertMarkdownLink, .insertTable, .insertBase, .attach, .draw, .find, .findAndReplace,
             .dismissKeyboard, .followLink, .quote, .insertCodeBlock, .insertCallout, .insertMathBlock, .insertEmbedBlock, .insertEmbed,
             .insertFootnote, .toggleFold, .deleteBlock, .deleteSelection, .key, .textColor, .highlightColor, .insertMath,
             .mathSnippet:
            return nil
        }
    }

    /// `[[Note|shown]]` becomes `shown`, `[[Note]]` becomes `Note`, `[words](address)` becomes `words`;
    /// a bare web address has no markup to drop.
    static func removingLink(at location: Int, in text: NSString) -> MarkdownTextEdit? {
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        let line = text.substring(with: lineRange)
        guard let located = LinkLocator.locatedLink(in: line, at: location - lineRange.location, includesEnd: true) else { return nil }
        let written = (line as NSString).substring(with: located.range)
        let shownWords: String
        if written.hasPrefix("[["), written.hasSuffix("]]") {
            let inside = String(written.dropFirst(2).dropLast(2))
            shownWords = inside.split(separator: "|", maxSplits: 1).last.map(String.init) ?? inside
        } else if written.hasPrefix("["), let closing = written.range(of: "](") {
            shownWords = String(written[written.index(after: written.startIndex)..<closing.lowerBound])
        } else {
            return nil
        }
        let range = NSRange(location: lineRange.location + located.range.location, length: located.range.length)
        return MarkdownTextEdit(range: range, replacement: shownWords,
                                selectionAfter: NSRange(location: range.location + (shownWords as NSString).length, length: 0))
    }
}

/// The table the keyboard bar last read, by its source: a cursor moving inside a table reads the same source
/// again and takes the parsed table from here. Used on the main thread by the bar that owns it.
final class KeyboardBarTableContextCache {
    private var blockSource: String?
    private var table: MarkdownTable?

    init() {}

    func table(for source: String) -> MarkdownTable? {
        source == blockSource ? table : nil
    }

    func remember(_ table: MarkdownTable, for source: String) {
        blockSource = source
        self.table = table
    }
}
