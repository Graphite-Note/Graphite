/**
 * File: BlockHandleQuotes.swift
 * -----------------------------
 * Layer: Core
 * Description: Turning the block of a handle into a quote or a callout, at the margin or inside its list item.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

extension BlockHandleEditing {
    /// Makes the block's lines a note callout, as Obsidian writes one: `> [!note]` above them, each line quoted.
    public static func turningIntoCallout(_ block: HandleBlock, in text: NSString) -> MarkdownTextEdit {
        quoting(block, firstLine: "[!note]", in: text)
    }

    /// Makes the block's lines a quote.
    public static func turningIntoQuote(_ block: HandleBlock, in text: NSString) -> MarkdownTextEdit {
        quoting(block, firstLine: nil, in: text)
    }

    /// The block's lines in a quote, under `firstLine` when there is one. In a list item the quote marks stand under the
    /// item's text: at the margin they would end the list, and make code or part of the quote of the lines after them.
    /// A blank line keeps a quote right under the block out of the new one.
    private static func quoting(_ block: HandleBlock, firstLine: String?, in text: NSString) -> MarkdownTextEdit {
        let lineBreak = lineBreak(of: text)
        let range = rangeBeforeIdentifier(of: block, in: text)
        // Split at the line feed alone, so every line keeps the break it has: a Windows note can hold lines that end in one.
        let lines = text.substring(with: range).components(separatedBy: "\n")
        let indentation = isInListItem(block, in: text) ? indentation(of: lines[0]) : ""
        let quotedLines = lines.map { line in
            let quotedText = line.dropFirst(min(indentation.count, Self.indentation(of: line).count))
            return indentation + (quotedText.isEmpty || quotedText == "\r" ? ">" : "> ") + quotedText
        }
        let quote = (firstLine.map { firstLine in indentation + "> " + firstLine + lineBreak } ?? "") + quotedLines.joined(separator: "\n")
        let end = NSMaxRange(block.range), nextLine = NSMaxRange(text.lineRange(for: block.range))
        let selectionAfter = NSRange(location: range.location + quote.utf16.count, length: 0)
        guard nextLine < text.length, line(at: nextLine, in: text).drop(while: { character in character == " " || character == "\t" }).hasPrefix(">")
        else { return MarkdownTextEdit(range: range, replacement: quote, selectionAfter: selectionAfter) }
        let identifier = text.substring(with: NSRange(location: NSMaxRange(range), length: end - NSMaxRange(range)))
        return MarkdownTextEdit(range: block.range, replacement: quote + identifier + lineBreak, selectionAfter: selectionAfter)
    }

    /// Whether the block is part of a list item, as a nested item and an item's second paragraph are.
    public static func isInListItem(_ block: HandleBlock, in text: NSString) -> Bool {
        ListItemContainers.containerColumn(ofLineAt: block.range.location, in: text) > 0
    }
}
