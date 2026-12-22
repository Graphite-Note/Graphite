/**
 * File: NotePropertyListLines.swift
 * ---------------------------------
 * Layer: Core
 * Description: The YAML lines of a list property whose items changed: an item that stays keeps its line, so a number, a
 *              date, a comment and the quotes used are left as written, and only a new item is written anew.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import Yams

enum NotePropertyListLines {
    /// The lines of the list `key`, without line breaks, holding `items` where `sequence` was written. `writtenLines` are
    /// the lines that hold it now, also without line breaks, the key's first, and `firstLineNumber` is that line's number
    /// in the YAML `sequence` was read from, counted from 1 as Yams counts.
    static func lines(of items: [String], key: String, replacing sequence: Node.Sequence, writtenLines: [String], firstLineNumber: Int) -> [String] {
        guard !items.isEmpty else { return ["\(key): []"] }
        let spellings = ItemSpellings(of: sequence)
        guard let layout = BlockLayout(sequence, writtenLines: writtenLines, firstLineNumber: firstLineNumber) else {
            // `[2024, 2025]`, or items that do not each start a line: a block list, as Obsidian writes lists.
            return ["\(key):"] + items.map { item in "  - \(spellings.spelling(of: item))" }
        }
        // Each item takes the line of the first item written with the same text that no item before it took.
        var unusedPositions = Array(sequence.indices)
        let positions = items.map { item -> Int? in
            guard let match = unusedPositions.firstIndex(where: { position in sequence[position].scalar?.string == item }) else { return nil }
            return unusedPositions.remove(at: match)
        }
        var lines = layout.opening
        var removedPositions = unusedPositions[...]
        for (item, position) in zip(items, positions) {
            guard let position else {
                lines.append(layout.marker + spellings.spelling(of: item))
                continue
            }
            // Comments above an item that was removed may describe the ones after it.
            while let removed = removedPositions.first, removed < position {
                lines += layout.commentsAbove[removed]
                removedPositions.removeFirst()
            }
            lines += layout.commentsAbove[position] + layout.itemLines[position]
        }
        return lines + removedPositions.flatMap { position in layout.commentsAbove[position] }
    }

    /// How a list writes its items, read once for all of them.
    private struct ItemSpellings {
        private enum Kind { case number, date, dateTime, text }

        private let plainItems: Set<String>
        /// What every item is; nil when they differ.
        private let sharedKind: Kind?

        init(of sequence: Node.Sequence) {
            let texts = sequence.map { node in node.scalar.flatMap { scalar in scalar.style == .plain ? scalar.string : nil } }
            plainItems = Set(texts.compactMap(\.self))
            let kinds = Set(texts.map { text in text.map(Self.kind(ofPlainText:)) ?? .text })
            sharedKind = kinds.count == 1 ? kinds.first : nil
        }

        /// An item as YAML: as written when the list holds it without quotes; else a number or date beside numbers or dates
        /// only is written as they are, and any other text with the quotes it needs.
        func spelling(of item: String) -> String {
            if !item.isEmpty, !item.contains(where: \.isNewline), plainItems.contains(item) { return item }
            let kind = Self.kind(ofPlainText: item)
            if kind != .text, kind == sharedKind, kind != .number || !Self.isIdentifier(item) { return item }
            return NoteProperties.quotedIfNeeded(item)
        }

        /// Digits another app would not give back as written: a telephone number or a postal code (`0791`), or more of them
        /// than a number holds.
        private static func isIdentifier(_ text: String) -> Bool {
            let digits = text.drop { character in character == "-" || character == "+" }
            return digits.prefix(while: \.isNumber).count > 15 || (digits.first == "0" && digits.dropFirst().first?.isNumber == true)
        }

        private static func kind(ofPlainText text: String) -> Kind {
            switch NoteProperties.value(ofScalarText: text, isPlain: true, declaredType: nil) {
            case .number: .number
            case .date: .date
            case .dateTime: .dateTime
            case .empty, .text, .list, .checkbox, .unsupported: .text
            }
        }
    }

    /// Where a list written with one item on each line (`- item`) has its parts.
    private struct BlockLayout {
        /// The key's line and what follows it above the first item and its comments.
        let opening: [String]
        /// The indentation, the dash and the space before the first item, which a new item gets too.
        let marker: String
        let commentsAbove: [[String]]
        let itemLines: [[String]]

        init?(_ sequence: Node.Sequence, writtenLines: [String], firstLineNumber: Int) {
            guard sequence.style != .flow else { return nil }
            var starts: [Int] = []
            for node in sequence {
                guard let lineNumber = node.mark?.line else { return nil }
                let start = lineNumber - firstLineNumber
                guard start > (starts.last ?? 0), writtenLines.indices.contains(start),
                      Self.startsItem(writtenLines[start]) else { return nil }
                starts.append(start)
            }
            guard let firstStart = starts.first else { return nil }
            // The comments and empty lines between two items go with the one after them.
            var commentStarts: [Int] = []
            for (position, start) in starts.enumerated() {
                let previousStart = position == 0 ? 0 : starts[position - 1]
                let previousStyle = position == 0 ? nil : sequence[position - 1].scalar?.style
                var commentStart = start
                // In a text block (`- |`) a line with `#` is text.
                if previousStyle != .literal, previousStyle != .folded {
                    while commentStart - 1 > previousStart, Self.isCommentOrBlank(writtenLines[commentStart - 1]) { commentStart -= 1 }
                    // So it is in quotes that end on a later line.
                    if previousStyle == .singleQuoted || previousStyle == .doubleQuoted {
                        while commentStart < start, !Self.isWholeYAML(writtenLines[previousStart..<commentStart]) { commentStart += 1 }
                    }
                }
                commentStarts.append(commentStart)
            }
            opening = Array(writtenLines[..<commentStarts[0]])
            marker = String(writtenLines[firstStart].prefix { character in character == " " || character == "\t" }) + "- "
            commentsAbove = zip(commentStarts, starts).map { commentStart, start in Array(writtenLines[commentStart..<start]) }
            itemLines = starts.indices.map { position in
                Array(writtenLines[starts[position]..<(position + 1 < starts.count ? commentStarts[position + 1] : writtenLines.count)])
            }
        }

        /// A dash with a space or nothing after it; `-5` on the line below its dash is the item itself.
        private static func startsItem(_ line: String) -> Bool {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            return trimmedLine == "-" || trimmedLine.hasPrefix("- ") || trimmedLine.hasPrefix("-\t")
        }

        private static func isWholeYAML(_ lines: ArraySlice<String>) -> Bool {
            (try? BoundedYAML.composed(lines.joined(separator: "\n"))) != nil // Quotes left open are none, which is the question here.
        }

        private static func isCommentOrBlank(_ line: String) -> Bool {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            return trimmedLine.isEmpty || trimmedLine.hasPrefix("#")
        }
    }
}
