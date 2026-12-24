/**
 * File: ListItemLinesLeftOut.swift
 * --------------------------------
 * Layer: Core
 * Description: The lines of a numbered item that a longer number would leave outside it, and where to indent them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// `   - a` is a list in `9. b`, and none in `10. b`, whose text starts a column further right.
enum ListItemLinesLeftOut {
    /// Where the lines of the item at `lineStart` get `columns` more spaces, as many as the longer `marker` it is about to get
    /// moves its text. When all of them still reach the text, as after a tab, they stay as written.
    /// - Returns: Nil when nothing is to be indented.
    static func placesToIndent(ofItem item: MarkdownListSyntax.ListLine, atLineStart lineStart: Int, byNewMarker marker: String,
                               in text: NSString) -> (places: [Int], columns: Int)? {
        guard !item.quotePrefix.contains("\t") else { return nil }
        let quoteWidth = item.quotePrefix.utf16.count
        let itemColumn = contentColumn(of: item, after: item.marker), columns = contentColumn(of: item, after: marker) - itemColumn
        guard columns > 0 else { return nil }
        // After a `>` with no space the item starts at once, but the first space of a line below it belongs to the `>`.
        let lineTextColumn = itemColumn + (item.quotePrefix.hasSuffix(">") ? 1 : 0)
        /// Where the item's lines reach its text.
        var places: [Int] = []
        var leavesLinesOut = false
        var fences = CodeFenceTracker()
        var location = lineStart
        while location < text.length {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            defer { location = NSMaxRange(lineRange) }
            guard let line = MarkdownEditing.lineContents(in: text, range: lineRange).first?.content else { break }
            let isCode = fences.isCodeLine(quotedLine: line)
            if location == lineStart || MarkdownEditing.isBlankLine(line, inQuoteOfDepth: item.quoteDepth) { continue }
            guard line.hasPrefix(item.quotePrefix) else { break }
            let indentation = line.dropFirst(item.quotePrefix.count).prefix { character in character == " " || character == "\t" }
            let lineColumn = column(after: indentation, from: quoteWidth)
            guard lineColumn >= lineTextColumn else { break }
            if lineColumn < lineTextColumn + columns { leavesLinesOut = true }
            var length = 0
            while column(after: indentation.prefix(length), from: quoteWidth) < lineTextColumn { length += 1 }
            // A tab after a space would take up another width there; in code it is the code's own.
            if !isCode, length > 0, indentation.dropFirst(length - 1).hasPrefix(" \t") { return nil }
            places.append(location + quoteWidth + length)
        }
        return leavesLinesOut ? (places, columns) : nil
    }

    /// The column at which the text of `item` starts with `marker` in place of its own.
    private static func contentColumn(of item: MarkdownListSyntax.ListLine, after marker: String) -> Int {
        let markerEnd = column(after: item.indentation, from: item.quotePrefix.utf16.count) + marker.utf16.count
        let textStart = column(after: item.spacing, from: markerEnd)
        // After more than four spaces comes code, and the item starts right after its marker.
        return (1...4).contains(textStart - markerEnd) ? textStart : markerEnd + 1
    }

    /// The column after `text`, which starts at `column`: a tab goes on to the next multiple of four.
    private static func column(after text: some StringProtocol, from column: Int) -> Int {
        text.utf8.reduce(column) { column, byte in byte == UInt8(ascii: "\t") ? (column / 4 + 1) * 4 : column + 1 }
    }
}
