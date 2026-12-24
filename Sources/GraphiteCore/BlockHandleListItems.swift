/**
 * File: BlockHandleListItems.swift
 * --------------------------------
 * Layer: Core
 * Description: The indentation and the `^id` a list item moved by its block handle takes at its new place, so it stays
 *              an item there and links still name it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

extension BlockHandleEditing {
    /// A moved list item's lines with an indentation that keeps it an item at `location`, a line's start: its own where
    /// that fits, otherwise that of the item above it, and none outside a list, where Markdown reads lines indented by
    /// four columns as code. Above a deeper item, or deeper text of an item, it takes that line's: any less, and the item
    /// would take the ones below it from the item they are in.
    static func reindented(_ itemText: String, at location: Int, in text: NSString) -> String {
        let indentation = indentation(of: itemText)
        var itemText = itemText
        let columns = ListItemContainers.leadingColumns(of: itemText)
        let textAbove = trimmed(NSRange(location: 0, length: location), in: text)
        let itemAbove = textAbove.length == 0 ? nil : itemHolding(lineAt: textAbove.length, in: text), lineBelow = line(at: location, in: text)
        var newIndentation = indentation
        if let itemAbove {
            let lineAbove = line(at: textAbove.length, in: text)
            let deepestColumns = ListItemContainers.leadingColumns(of: itemAbove) + maximumNestingColumns
            if columns > deepestColumns {
                newIndentation = Self.indentation(of: ListItemContainers.leadingColumns(of: lineAbove) > deepestColumns ? itemAbove : lineAbove)
            }
        } else {
            newIndentation = ""
        }
        if itemAbove != nil || (location < text.length && MarkdownListSyntax.isListItem(lineBelow) && !lineBelow.hasPrefix(">")) {
            itemText = withListIdentifierOnItem(itemText)
        }
        if location < text.length, let columnsBelow = listColumns(of: lineBelow), columnsBelow > ListItemContainers.leadingColumns(of: newIndentation),
           MarkdownListSyntax.isListItem(lineBelow) || isTextOfListItem(columns: columnsBelow, above: location, in: text) {
            newIndentation = Self.indentation(of: lineBelow)
        }
        return withIndentation(newIndentation, itemText)
    }

    /// `blockText` with `newIndentation` in place of its first line's, taken from every line as far as it has it.
    static func withIndentation(_ newIndentation: String, _ blockText: String) -> String {
        let source = blockText as NSString, indentation = indentation(of: blockText)
        guard newIndentation != indentation else { return blockText }
        var result = ""
        var lineStart = 0
        while lineStart < source.length {
            let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
            let lineText = source.substring(with: lineRange)
            let removed = min(indentation.count, Self.indentation(of: lineText).count)
            result += isBlank(lineRange, in: source) ? lineText : newIndentation + String(lineText.dropFirst(removed))
            lineStart = NSMaxRange(lineRange)
        }
        return result
    }

    /// The only item of a list, moved into another list, with the `^id` of its list on a line right under its own text: after
    /// a blank line it would name the whole other list. An item with an `^id` of its own keeps both.
    private static func withListIdentifierOnItem(_ itemText: String) -> String {
        let source = itemText as NSString
        let noteBlocks = NoteBlocks.blocks(in: itemText)
        guard let item = noteBlocks.first, item.kind == .listItem, item.identifier == nil,
              let list = noteBlocks.last(where: { noteBlock in noteBlock.kind == .list }), let identifier = list.identifier,
              let listLine = MarkdownListSyntax.listLine(line(at: 0, in: source)) else { return itemText }
        let contentIndentation = listLine.indentation + String(repeating: " ", count: (listLine.marker + listLine.spacing).utf16.count)
        let withoutIdentifier = source.substring(to: NSMaxRange(list.range)) as NSString
        return withoutIdentifier.replacingCharacters(in: NSRange(location: NSMaxRange(item.range), length: 0),
                                                     with: lineBreak(of: source) + contentIndentation + "^" + identifier)
    }

    /// How much deeper than the item above it an item is still nested in it: one level of four columns.
    private static let maximumNestingColumns = 4

    /// The columns a line of a list is indented by, an item's or one under an item; nil for a line outside a list.
    private static func listColumns(of line: String) -> Int? {
        let columns = ListItemContainers.leadingColumns(of: line)
        guard columns > 0 || (MarkdownListSyntax.isListItem(line) && !line.hasPrefix(">")) else { return nil }
        return columns
    }

    /// The line of the list item that the line at `location` starts, or is indented text or code of; nil outside a list.
    private static func itemHolding(lineAt location: Int, in text: NSString) -> String? {
        let line = line(at: location, in: text)
        if let listLine = MarkdownListSyntax.listLine(line), listLine.isListItem { return listLine.quotePrefix.isEmpty ? line : nil }
        return item(holdingLineIndentedBy: ListItemContainers.leadingColumns(of: line),
                    above: text.lineRange(for: NSRange(location: location, length: 0)).location, in: text)
    }

    static func indentation(of line: String) -> String {
        String(line.prefix { character in character == " " || character == "\t" })
    }
}
