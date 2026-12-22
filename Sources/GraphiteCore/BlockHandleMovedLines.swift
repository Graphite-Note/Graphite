/**
 * File: BlockHandleMovedLines.swift
 * ---------------------------------
 * Layer: Core
 * Description: What keeps every block of a note what it is while one is moved, copied or deleted: the indentation a
 *              block taken out of or put into a list item needs, the blank line between two texts whose block between
 *              them went, and the empty line that keeps a rule on the first line from opening the note's properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension BlockHandleEditing {
    /// The columns that make a line code where no list item holds it.
    private static let codeColumns = 4

    /// The lines of a moved block that is no list item, with the indentation that keeps every block what it is at
    /// `location`, a line's start: that of the line below when it is text of a list item, which the block would end
    /// otherwise, and none where the block's own would make code of it. Code written by its indentation keeps it.
    static func indentedForItsPlace(_ block: HandleBlock, text blockText: String, at location: Int, in text: NSString) -> String {
        let firstLine = line(at: 0, in: blockText as NSString), columns = ListItemContainers.leadingColumns(of: firstLine)
        if block.kind == .code, MarkdownFenceSyntax.opening(firstLine.trimmingCharacters(in: .whitespaces)) == nil { return blockText }
        if location < text.length {
            let lineBelow = line(at: location, in: text)
            if !MarkdownListSyntax.isListItem(lineBelow),
               isTextOfListItem(columns: ListItemContainers.leadingColumns(of: lineBelow), above: location, in: text) {
                return withIndentation(indentation(of: lineBelow), blockText)
            }
        }
        guard columns >= codeColumns, !isTextOfListItem(columns: columns, above: location, in: text) else { return blockText }
        return withIndentation("", blockText)
    }

    /// Whether a line indented by `columns` at `location` is text of a list item above it: deeper than the item's marker,
    /// and not so deep under its text that it is code in the item.
    private static func isTextOfListItem(columns: Int, above location: Int, in text: NSString) -> Bool {
        guard columns > 0 else { return false }
        var lineStart = location
        while lineStart > 0 {
            let lineRange = text.lineRange(for: NSRange(location: lineStart - 1, length: 0))
            lineStart = lineRange.location
            if isBlank(lineRange, in: text) { continue }
            let lineAbove = line(at: lineStart, in: text), columnsAbove = ListItemContainers.leadingColumns(of: lineAbove)
            if columnsAbove < columns, let listLine = MarkdownListSyntax.listLine(lineAbove), listLine.isListItem, listLine.quotePrefix.isEmpty {
                return columns < columnsAbove + (listLine.marker + " ").utf16.count + codeColumns
            }
            // A line at the margin that is no item ends the list.
            if columnsAbove == 0 { return false }
        }
        return false
    }

    /// The blank line that keeps the lines above and below `range`, the lines of `block`, two blocks once they are taken
    /// out: text right under a table, formula or fence would go on with the paragraph above it, and a `---` there would
    /// make a heading of that paragraph.
    static func separator(takingOut block: HandleBlock, lines range: NSRange, of text: NSString) -> String {
        let quoteSeparator = quoteSeparator(takingOut: range, of: text)
        guard quoteSeparator.isEmpty, range.location > FrontmatterLocator.length(in: text), NSMaxRange(range) < text.length else { return quoteSeparator }
        switch block.kind {
        case .paragraph, .listItem, .heading: return ""
        case .quote, .callout, .table, .code, .math, .rule: break
        }
        let lineAbove = line(at: range.location - 1, in: text), lineBelow = line(at: NSMaxRange(range), in: text)
        let isTextBelow = MarkdownHeadingSyntax.isParagraphText(lineBelow) || MarkdownHeadingSyntax.setextUnderlineLevel(lineBelow) != nil
        return isTextBelow && takesTextBelow(lineAbove) ? lineBreak(of: text) : ""
    }

    /// Whether plain text right under `line` goes on with its block: a paragraph, a list item, a quote or a table.
    private static func takesTextBelow(_ line: String) -> Bool {
        MarkdownHeadingSyntax.isParagraphText(line) || MarkdownListSyntax.isListItem(line) || line.hasPrefix(">")
    }

    /// `result` with an empty line before it when its first line, a rule, would open properties that `text` does not
    /// have: a rule moved or left at the top of a note hid everything down to the next rule.
    static func keepingOutOfProperties(_ result: NSString, madeFrom text: NSString) -> (result: NSString, addedLength: Int) {
        guard FrontmatterLocator.length(in: result) > 0, FrontmatterLocator.length(in: text) == 0 else { return (result, 0) }
        let emptyLine = lineBreak(of: text)
        return ((emptyLine + (result as String)) as NSString, emptyLine.utf16.count)
    }
}
