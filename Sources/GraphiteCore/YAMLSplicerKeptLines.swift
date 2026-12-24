/**
 * File: YAMLSplicerKeptLines.swift
 * --------------------------------
 * Layer: Core
 * Description: Finds what stays written when an entry of a .base file is changed, moved or gets a neighbour: the last lines
 *              of a text block (`|`, `>`), which can look like blank or comment lines, and the comments of an entry.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import Yams

extension WrittenYAMLNode {
    /// The text block (`|` or `>`) this node ends with, itself or its last entry's or item's, or nil.
    var lastTextBlock: (text: String, line: Int, column: Int)? {
        switch content {
        case .scalar(let text, _):
            guard !isAlias, let style = node.scalar?.style, style == .literal || style == .folded, let line, let column else { return nil }
            return (text, line, column)
        case .sequence(let items):
            return isAlias ? nil : items.last?.lastTextBlock
        case .mapping(let entries):
            return isAlias ? nil : entries.last?.value.lastTextBlock
        }
    }
}

extension YAMLSplicer {
    /// The end of the lines from `contentEnd` to `end` that are text of the block `node` ends with: a line of its text
    /// that starts with `#`, and the blank lines a `|+` block keeps.
    func textBlockEnd(of node: WrittenYAMLNode, contentEnd: Int, end: Int) -> Int {
        guard let textBlock = node.lastTextBlock, textBlock.line < end else { return contentEnd }
        func isBlank(_ line: Int) -> Bool { sourceLines[line].content.allSatisfy { character in character == " " } }
        func indentation(_ line: Int) -> Int { sourceLines[line].content.prefix { character in character == " " }.count }
        var textEnd = textBlock.line + 1
        if let firstTextLine = (textEnd..<end).first(where: { line in !isBlank(line) }), indentation(firstTextLine) > 0 {
            for line in firstTextLine..<end where !isBlank(line) {
                guard indentation(line) >= indentation(firstTextLine) else { break }
                textEnd = line + 1
            }
        }
        if Self.blockHeader(of: sourceLines[textBlock.line], column: textBlock.column).contains("+") {
            while textEnd < end, isBlank(textEnd) { textEnd += 1 }
        }
        return max(contentEnd, textEnd)
    }

    /// The indicators of a text block, such as `|2-`, without a comment beside them.
    private static func blockHeader(of sourceLine: YAMLSourceLine, column: Int) -> Substring.UnicodeScalarView {
        sourceLine.content.unicodeScalars.dropFirst(column).drop { scalar in scalar != "|" && scalar != ">" }
            .prefix { scalar in scalar != " " && scalar != "\t" }
    }

    /// The lines of a file that ends in a text block without a line break, with the block's header saying so (`|` becomes
    /// `|-`): once an entry follows, the block's last line gets a line break, which must not become text. Nil for any other file.
    static func linesEndingTextBlock(of sourceLines: [YAMLSourceLine], tree: WrittenYAMLNode) -> [YAMLSourceLine]? {
        guard let textBlock = tree.lastTextBlock, !textBlock.text.isEmpty, !textBlock.text.hasSuffix("\n"),
              sourceLines.last?.terminator.isEmpty == true else { return nil }
        let headerLine = sourceLines[textBlock.line]
        let header = blockHeader(of: headerLine, column: textBlock.column)
        guard !header.isEmpty, !header.contains("-") else { return nil }
        let strippingHeader = String(String.UnicodeScalarView(header.filter { scalar in scalar != "+" })) + "-"
        let strippingLine = headerLine.content.replacingCharacters(in: header.startIndex..<header.endIndex, with: strippingHeader)
        var lines = sourceLines
        lines[textBlock.line] = YAMLSourceLine(content: strippingLine[...], terminator: headerLine.terminator)
        return lines
    }

    /// The comment beside an entry written on one line (`limit: 10 # keep me`), with the space before it: the first ` #` whose removal leaves the
    /// entry reading the same, so a `#` inside quotes is never taken for one. As for a note's properties.
    func commentBeside(_ entry: (key: WrittenYAMLNode, value: WrittenYAMLNode), line: Int, column: Int) -> String? {
        let scalars = Array(sourceLines[line].content.unicodeScalars.dropFirst(column))
        func text(_ range: Range<Int>) -> String { String(String.UnicodeScalarView(scalars[range])) }
        for index in scalars.indices.dropFirst() where scalars[index] == "#" && (scalars[index - 1] == " " || scalars[index - 1] == "\t") {
            // A part that is no YAML ends inside quotes: the comment starts later.
            guard let mapping = try? BoundedYAML.composed(text(0..<index))?.mapping, // See above.
                  mapping.count == 1, let pair = mapping.first,
                  WrittenYAMLNode(pair.key, sourceLines: nil).hasSameMeaning(as: entry.key),
                  WrittenYAMLNode(pair.value, sourceLines: nil).hasSameMeaning(as: entry.value) else { continue }
            let valueEnd = scalars[..<index].lastIndex { scalar in scalar != " " && scalar != "\t" } ?? 0
            return text(valueEnd + 1..<scalars.count)
        }
        return nil
    }

    /// `comment` after the first of `entryLines`, a value written anew. A value over several lines, as a list has, begins under
    /// its key, or under a block's header: elsewhere the text may be inside quotes and is left as it is.
    static func adding(_ comment: String, besideFirstOf entryLines: [String], lineEnding: String) -> [String] {
        guard let firstLine = entryLines.first?.dropLast(1), entryLines.count == 1 || firstLine.hasSuffix(":") || isBlockScalarHeader(String(firstLine)) else {
            return entryLines
        }
        return [firstLine + comment + lineEnding] + entryLines.dropFirst()
    }

    /// The lines of a list whose items were put in another order, some of them removed or added perhaps: a kept item goes with
    /// its own lines, the comment beside it and the lines above it, which come after the item before. The lines above a
    /// removed item stay with the next kept one. Nil when no kept item moves, and for a list with aliases, whose anchors must
    /// come first.
    func reorderedItemLines(of editedItems: [WrittenYAMLNode], original originalItems: [WrittenYAMLNode], itemLines: [Int], regionEnd: Int,
                            itemPrefix: String) -> [String]? {
        let pairedIndices = RewrittenYAMLWriter.pairedIndices(of: editedItems, with: originalItems)
        let keptIndices = zip(editedItems, pairedIndices).map { editedItem, originalIndex in
            originalIndex.flatMap { originalIndex in editedItem.hasSameMeaning(as: originalItems[originalIndex]) ? originalIndex : nil }
        }
        let moves = editedItems.count != originalItems.count || keptIndices.enumerated().contains { editedIndex, originalIndex in
            originalIndex != nil && originalIndex != editedIndex
        }
        guard moves, keptIndices.contains(where: { originalIndex in originalIndex != nil }), !originalItems.contains(where: \.isAlias) else { return nil }

        var linesAbove: [Int: [String]] = [:]
        var waitingLines: [String] = []
        var previousEnd = itemLines[0]
        var contentRanges: [Range<Int>] = []
        for (originalIndex, itemStart) in itemLines.enumerated() {
            let itemEnd = originalIndex + 1 < itemLines.count ? itemLines[originalIndex + 1] : regionEnd
            waitingLines += sourceText(previousEnd..<itemStart)
            previousEnd = textBlockEnd(of: originalItems[originalIndex], contentEnd: contentEnd(start: itemStart, end: itemEnd), end: itemEnd)
            contentRanges.append(itemStart..<previousEnd)
            if keptIndices.contains(originalIndex) {
                linesAbove[originalIndex] = waitingLines
                waitingLines = []
            }
        }
        var output: [String] = []
        for (editedIndex, editedItem) in editedItems.enumerated() {
            if let originalIndex = keptIndices[editedIndex] {
                output += (linesAbove[originalIndex] ?? []) + sourceText(contentRanges[originalIndex])
            } else {
                let replacedItem = pairedIndices[editedIndex].map { originalIndex in originalItems[originalIndex] }
                guard let lines = serializedItemLines(of: [(editedItem, replacedItem)], replacedLines: itemLines[0]..<regionEnd,
                                                      firstLinePrefix: itemPrefix, continuationPrefix: itemPrefix) else { return nil }
                output += lines
            }
        }
        return output + waitingLines + sourceText(previousEnd..<regionEnd)
    }
}
