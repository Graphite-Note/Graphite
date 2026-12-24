/**
 * File: BlockHandleMovedLines.swift
 * ---------------------------------
 * Layer: Core
 * Description: What keeps every block of a note what it is while one is moved, copied or deleted: the indentation a
 *              block taken out of or put into a list item needs, the blank line between two texts whose block between
 *              them went, and the empty line that keeps a rule on the first line from opening the note's properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

extension BlockHandleEditing {
    /// The edit to `result`, in which `block` moved from `oldPlace` to `movedRange`, the cursor at its start. The numbered
    /// lists a list item leaves and joins are counted again, as when it is dragged as text.
    static func edit(from text: NSString, to result: NSString, moving block: HandleBlock, from oldPlace: Int,
                     to movedRange: NSRange) -> MarkdownTextEdit? {
        var result = result, cursor = movedRange.location
        if block.kind == .listItem {
            let places = [ListCountingPlace(range: NSRange(location: min(oldPlace, result.length), length: 0), countsItemBelow: true,
                                            listStart: MarkdownEditing.listStart(losingItemsIn: block.range, of: text, tabSize: 4)),
                          ListCountingPlace(range: movedRange, holdsMovedItems: true)]
            let counted = MarkdownEditing.countingLists(at: places, in: result, selection: NSRange(location: cursor, length: 0), tabSize: 4)
            (result, cursor) = (counted.text, counted.selection.location)
        }
        return smallestEdit(from: text, to: result, selectionAfter: NSRange(location: cursor, length: 0))
    }

    /// The columns that make a line code where no list item holds it.
    private static let codeColumns = 4

    /// The lines of a moved block that is no list item, with the indentation that keeps every block what it is at
    /// `location`, a line's start: that of the line below when it is text of a list item, which the block would end
    /// otherwise, and none where the block's own would make code of it. Code written by its indentation keeps it, except
    /// under a list item, whose text it would become: there it gets fences.
    /// - Parameter lineBreak: The note's, as `text`, without the block, can have none left.
    static func indentedForItsPlace(_ block: HandleBlock, text blockText: String, at location: Int, in text: NSString, lineBreak: String) -> String {
        var blockText = blockText
        var columns = ListItemContainers.leadingColumns(of: blockText)
        if block.kind == .code, columns >= codeColumns,
           MarkdownFenceSyntax.opening(line(at: 0, in: blockText as NSString).trimmingCharacters(in: .whitespaces)) == nil {
            guard isTextOfListItem(columns: codeColumns, above: location, in: text) else { return blockText }
            blockText = fenced(blockText, lineBreak: lineBreak)
            columns = 0
        }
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
    static func isTextOfListItem(columns: Int, above location: Int, in text: NSString) -> Bool {
        guard let itemLine = item(holdingLineIndentedBy: columns, above: location, in: text),
              let listLine = MarkdownListSyntax.listLine(itemLine) else { return false }
        return columns < ListItemContainers.leadingColumns(of: itemLine) + (listLine.marker + " ").utf16.count + codeColumns
    }

    /// The line of the list item that a line indented by `columns` at `location` is in: the closest above with its marker
    /// further left that no text between them ended. Nil outside a list.
    static func item(holdingLineIndentedBy columns: Int, above location: Int, in text: NSString) -> String? {
        guard columns > 0 else { return nil }
        // An item goes on as long as the lines under it are deeper than its marker.
        var leastColumns = columns
        var lineStart = location
        while lineStart > 0 {
            let lineRange = text.lineRange(for: NSRange(location: lineStart - 1, length: 0))
            lineStart = lineRange.location
            if isBlank(lineRange, in: text) { continue }
            let lineAbove = line(at: lineStart, in: text), columnsAbove = ListItemContainers.leadingColumns(of: lineAbove)
            guard columnsAbove < leastColumns else { continue }
            if let listLine = MarkdownListSyntax.listLine(lineAbove), listLine.isListItem, listLine.quotePrefix.isEmpty { return lineAbove }
            // A line that is no item ends the items it is not deeper than, unless it goes on with the text right above it.
            guard !NoteBlocks.continuesTextLazily(lineAbove) || !touchesText(aboveLineAt: lineStart, in: text)
                || MarkdownFenceSyntax.opening(line(at: lineStart - 1, in: text).trimmingCharacters(in: .whitespaces)) != nil else { continue }
            guard columnsAbove > 0 else { return nil }
            leastColumns = columnsAbove
        }
        return nil
    }

    /// A paragraph that its indentation makes code in a list item, which the note's blocks call text, as that code: with the
    /// indentation it has under no item. Nil for every other block.
    static func codeInAListItem(_ block: HandleBlock, text blockText: String, in text: NSString) -> (block: HandleBlock, blockText: String)? {
        let columns = ListItemContainers.leadingColumns(of: blockText)
        guard block.kind == .paragraph, columns >= codeColumns,
              !isTextOfListItem(columns: columns, above: block.range.location, in: text) else { return nil }
        let itemColumn = min(ListItemContainers.containerColumn(ofLineAt: block.range.location, quoteDepth: 0, in: text), columns - codeColumns)
        let source = blockText as NSString
        var code = ""
        var lineStart = 0
        while lineStart < source.length {
            let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
            code += dropping(columns: itemColumn, of: source.substring(with: lineRange))
            lineStart = NSMaxRange(lineRange)
        }
        return (HandleBlock(kind: .code, range: block.range), code)
    }

    /// `line` without the spaces and tabs of its first `columns` columns.
    private static func dropping(columns: Int, of line: String) -> Substring {
        var column = 0
        return line.drop { character in
            guard column < columns, character == " " || character == "\t" else { return false }
            column += character == "\t" ? codeColumns - column % codeColumns : 1
            return true
        }
    }

    /// Code written by its indentation as fenced code, without the four columns that made it code. An `^id` on a line of
    /// its own under it stays under the closing fence.
    private static func fenced(_ codeText: String, lineBreak: String) -> String {
        let source = codeText as NSString
        let code = NSMutableString()
        var identifier = ""
        var longestRun = 0
        var lineStart = 0
        while lineStart < source.length {
            let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
            let lineText = source.substring(with: lineRange)
            lineStart = NSMaxRange(lineRange)
            guard ListItemContainers.leadingColumns(of: lineText) >= codeColumns || isBlank(lineRange, in: source) else {
                identifier = lineText + source.substring(from: lineStart)
                break
            }
            code.append(String(dropping(columns: codeColumns, of: lineText)))
            longestRun = max(longestRun, lineText.split { character in character != "`" }.map(\.count).max() ?? 0)
        }
        let codeEnd = NSMaxRange(trimmed(NSRange(location: 0, length: code.length), in: code))
        let fence = String(repeating: "`", count: max(3, longestRun + 1))
        // The line breaks between the code and its `^id` go between the closing fence and the `^id`.
        return fence + lineBreak + code.substring(to: codeEnd) + lineBreak + fence + (identifier.isEmpty ? "" : code.substring(from: codeEnd) + identifier)
    }

    /// `text` with fences for the code written by its indentation that comes first at or after `location`, for a list item
    /// that comes to stand above it and would take it as its text.
    static func fencingCode(at location: Int, in text: NSString, lineBreak: String) -> NSString {
        guard let codeRange = indentedCode(at: location, in: text),
              !isTextOfListItem(columns: codeColumns, above: codeRange.location, in: text) else { return text }
        return text.replacingCharacters(in: codeRange, with: fenced(text.substring(with: codeRange), lineBreak: lineBreak)) as NSString
    }

    /// The code below `location`, where lines of `block` were taken out of `text`, which leaves `remaining`, with fences if
    /// a list above `location` would now take it as its text.
    static func fencingCode(leftUnderAListAt location: Int, in remaining: NSString, takingOut range: NSRange, of text: NSString) -> NSString {
        guard let codeRange = indentedCode(at: location, in: remaining),
              isTextOfListItem(columns: codeColumns, above: codeRange.location, in: remaining),
              let codeBefore = indentedCode(at: NSMaxRange(range), in: text),
              !isTextOfListItem(columns: codeColumns, above: codeBefore.location, in: text) else { return remaining }
        return remaining.replacingCharacters(in: codeRange, with: fenced(remaining.substring(with: codeRange), lineBreak: lineBreak(of: text))) as NSString
    }

    /// The lines indented as code that come first at or after `location`, a line's start; nil when other text does.
    private static func indentedCode(at location: Int, in text: NSString) -> NSRange? {
        let start = endOfBlankLines(from: location, in: text)
        var end = start
        var lineStart = start
        while lineStart < text.length {
            let lineRange = text.lineRange(for: NSRange(location: lineStart, length: 0))
            if !isBlank(lineRange, in: text) {
                guard ListItemContainers.leadingColumns(of: line(at: lineStart, in: text)) >= codeColumns else { break }
                end = contentEnd(of: lineRange, in: text)
            }
            lineStart = NSMaxRange(lineRange)
        }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    /// The blank line that keeps the lines above and below `range`, the lines of `block`, two blocks once they are taken
    /// out: text right under a table, formula or fence, or an item that ends with one, would go on with the paragraph above it, and a `---` there would
    /// make a heading of that paragraph.
    static func separator(takingOut block: HandleBlock, lines range: NSRange, of text: NSString) -> String {
        let quoteSeparator = quoteSeparator(takingOut: range, of: text)
        guard quoteSeparator.isEmpty, range.location > FrontmatterLocator.length(in: text), NSMaxRange(range) < text.length else { return quoteSeparator }
        switch block.kind {
        case .paragraph, .heading: return ""
        case .listItem, .quote, .callout, .table, .code, .math, .rule: break
        }
        let lineAbove = line(at: range.location - 1, in: text), lineBelow = line(at: NSMaxRange(range), in: text)
        let isTextBelow = MarkdownHeadingSyntax.isParagraphText(lineBelow) || MarkdownHeadingSyntax.setextUnderlineLevel(lineBelow) != nil
        return isTextBelow && takesTextBelow(lineAbove) ? lineBreak(of: text) : ""
    }

    /// Whether plain text right under `line` goes on with its block: a paragraph, a list item, a quote or a table.
    private static func takesTextBelow(_ line: String) -> Bool {
        // Without its indentation: four spaces before the text of a list item are no code.
        MarkdownHeadingSyntax.isParagraphText(line.trimmingCharacters(in: .whitespaces)) || MarkdownListSyntax.isListItem(line) || line.hasPrefix(">")
    }

    /// `result` with an empty line before it when its first line, a rule, would open properties that `text` does not
    /// have: a rule moved or left at the top of a note hid everything down to the next rule.
    static func keepingOutOfProperties(_ result: NSString, madeFrom text: NSString) -> (result: NSString, addedLength: Int) {
        guard FrontmatterLocator.length(in: result) > 0, FrontmatterLocator.length(in: text) == 0 else { return (result, 0) }
        let emptyLine = lineBreak(of: text)
        return ((emptyLine + (result as String)) as NSString, emptyLine.utf16.count)
    }
}
