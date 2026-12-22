/**
 * File: MarkdownBlocksSetApart.swift
 * ----------------------------------
 * Layer: Core
 * Description: Finds the links of a paragraph that a table follows, or a link definition starts, without an empty line between.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// A note's text as it is read for its links, with an empty line put before each table that stands right under text, and
/// after the link definitions (`[r]: Note.md`) that text follows directly.
///
/// The parser gives no place in the source to a paragraph that a table follows directly, and a wrong one to the table's
/// header, and it counts a paragraph's places without the definitions it starts with. Their Markdown links were missing from
/// the note's links or had no sure place: a rename left them broken.
/// The note itself is never changed; `noteLocation(of:)` takes a place in this text back to the note's.
package struct MarkdownBlocksSetApart {
    let text: String
    /// Where the empty lines were put, in UTF-16 units of the note's text, in ascending order.
    private let insertionLocations: [Int]

    init(of note: String) {
        insertionLocations = Self.insertionLocations(in: note, includesDefinitions: true)
        guard !insertionLocations.isEmpty else {
            text = note
            return
        }
        // Built part by part: an insertion into the whole text would move the rest of a long note for every table.
        let source = note as NSString
        let separated = NSMutableString(capacity: source.length + insertionLocations.count)
        var copiedLength = 0
        for location in insertionLocations {
            separated.append(source.substring(with: NSRange(location: copiedLength, length: location - copiedLength)) + "\n")
            copiedLength = location
        }
        separated.append(source.substring(from: copiedLength))
        text = separated as String
    }

    func noteLocation(of location: Int) -> Int {
        // How many line breaks come before the place, by halves: the one put before a header is at the header's place in the
        // note plus the ones put before it.
        var lowerBound = 0, upperBound = insertionLocations.count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if insertionLocations[middle] + middle < location { lowerBound = middle + 1 } else { upperBound = middle }
        }
        return location - lowerBound
    }

    /// Whether the note has a table right under text, for an index made before the links there were found.
    package static func hasTableUnderText(_ note: String) -> Bool {
        !insertionLocations(in: note, includesDefinitions: false).isEmpty
    }

    private struct Line {
        var start = 0
        /// Nothing but spaces and quote marks, as before the note's first line.
        var isBlank = true
        /// The dashes and bars under a table's header.
        var isDelimiterRow = false
        var startsWithTag = false
        var startsWithBracket = false
    }

    /// The starts of the lines an empty line goes before. One kind is a table's header right under a line of text: the line
    /// above the first line of dashes and bars since the last empty line. The other is the first line of text under the
    /// definitions that start a paragraph. It would end a block of HTML, whose text holds no links, so a table after a line
    /// that starts with a tag is left as it is.
    private static func insertionLocations(in note: String, includesDefinitions: Bool) -> [Int] {
        // Without a `|` there is no table, and without a `]:` no definition: most notes have neither.
        let mayHoldDefinition = includesDefinitions && note.contains("]:")
        guard mayHoldDefinition || note.utf8.contains(UInt8(ascii: "|")) else { return [] }
        let units = Array(note.utf16)
        let source = mayHoldDefinition ? note as NSString : ""
        let lineFeed = UInt16(UInt8(ascii: "\n")), carriageReturn = UInt16(UInt8(ascii: "\r"))
        var locations: [Int] = []
        var secondLineAbove = Line(), lineAbove = Line()
        var isPastTableOrTag = false
        var isLineAboveDefinition = false
        var location = 0
        while location < units.count {
            let line = line(startingAt: location, in: units)
            if line.isBlank {
                isPastTableOrTag = false
            } else if line.startsWithTag {
                isPastTableOrTag = true
            } else if line.isDelimiterRow, !isPastTableOrTag, !lineAbove.isBlank {
                // After an empty line a header written as a link definition would be one, and no header.
                let isDefinition = mayHoldDefinition && lineAbove.startsWithBracket && isWholeDefinition(lineAt: lineAbove.start, in: source)
                if !secondLineAbove.isBlank, !isDefinition, locations.last != lineAbove.start { locations.append(lineAbove.start) }
                isPastTableOrTag = true
            }
            if mayHoldDefinition {
                let isDefinition = line.startsWithBracket && (lineAbove.isBlank || isLineAboveDefinition) && isWholeDefinition(lineAt: location, in: source)
                if isLineAboveDefinition, !isDefinition, !line.isBlank, !mayBeTitle(lineAt: location, in: source) { locations.append(location) }
                isLineAboveDefinition = isDefinition
            }
            secondLineAbove = lineAbove
            lineAbove = line
            while location < units.count, units[location] != lineFeed, units[location] != carriageReturn { location += 1 }
            if location + 1 < units.count, units[location] == carriageReturn, units[location + 1] == lineFeed { location += 1 }
            location += 1
        }
        return locations.isEmpty ? [] : withoutCode(locations, in: note as NSString)
    }

    /// The `locations` where an empty line makes no other block of the lines around it. It has no quote marks, so it would
    /// end a quote with the code or HTML in it, whose text would be read for links; and a line indented by four columns
    /// or more, which goes on with the text above it, would be code after an empty line.
    private static func withoutCode(_ locations: [Int], in source: NSString) -> [Int] {
        let candidates = locations.filter { location in
            let (isQuoted, columns) = indentation(of: BlockHandleEditing.line(at: location, in: source))
            // The list items of a quote are not followed.
            let containerColumn = isQuoted ? 0 : ListItemContainers.containerColumn(ofLineAt: location, in: source)
            return columns < containerColumn + 4 && !followsHTMLInListItem(location, in: source)
        }
        let mayHoldFence = ["```", "~~~"].contains { fence in source.range(of: fence, options: .literal).location != NSNotFound }
        guard mayHoldFence, !candidates.isEmpty else { return candidates }
        var fences = CodeFenceTracker()
        var lineStart = 0
        return candidates.filter { location in
            var isCode = false
            while lineStart <= location, lineStart < source.length {
                let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
                isCode = fences.isCodeLine(quotedLine: source.substring(with: lineRange))
                lineStart = NSMaxRange(lineRange)
            }
            return !isCode
        }
    }

    /// How many columns the text of a line is indented by, counted from its last quote mark and the space behind it.
    private static func indentation(of line: String) -> (isQuoted: Bool, columns: Int) {
        var column = 0, contentStart = 0
        for unit in line.utf8 {
            switch unit {
            case UInt8(ascii: " "): column += 1
            case UInt8(ascii: "\t"): column += 4 - column % 4
            case UInt8(ascii: ">"):
                column += 1
                contentStart = column + 1
            default: return (contentStart > 0, column - contentStart)
            }
        }
        return (contentStart > 0, column - contentStart)
    }

    /// Whether a line between the last empty line and `location` starts a list item with a tag: `- <div>`.
    private static func followsHTMLInListItem(_ location: Int, in source: NSString) -> Bool {
        var lineStart = location
        while lineStart > 0 {
            lineStart = source.lineRange(for: NSRange(location: lineStart - 1, length: 0)).location
            let line = content(ofLineAt: lineStart, in: source)
            if line.isEmpty { return false }
            guard line.contains("<"), let listLine = MarkdownListSyntax.listLine(line), listLine.isListItem else { continue }
            if line.dropFirst(listLine.prefixLength).hasPrefix("<") { return true }
        }
        return false
    }

    /// The text of a line behind its quote marks.
    private static func content(ofLineAt location: Int, in source: NSString) -> String {
        MarkdownQuoteSyntax.markersAndTrimmedContent(of: BlockHandleEditing.line(at: location, in: source), maximumDepth: .max).content
    }

    /// Whether the line is a link definition with its destination, and nothing after it but a title in quotes.
    private static func isWholeDefinition(lineAt location: Int, in source: NSString) -> Bool {
        let line = content(ofLineAt: location, in: source) as NSString
        guard let definition = MarkdownLinkSyntax.definition(in: line, openingBracket: 0) else { return false }
        let rest = line.substring(from: NSMaxRange(definition.destinationRange)).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return true }
        return rest.count > 1 && [("\"", "\""), ("'", "'"), ("(", ")")].contains { quotes in rest.hasPrefix(quotes.0) && rest.hasSuffix(quotes.1) }
    }

    /// Whether the line may be the title of the definition above it.
    private static func mayBeTitle(lineAt location: Int, in source: NSString) -> Bool {
        content(ofLineAt: location, in: source).first.map { character in "\"'(".contains(character) } ?? false
    }

    /// Reads a line only as far as it can still be blank or a delimiter row, which for most lines is one character.
    private static func line(startingAt start: Int, in units: [UInt16]) -> Line {
        var line = Line(start: start)
        var hasBar = false, hasDash = false, hasOther = false
        var location = start
        reading: while location < units.count {
            switch units[location] {
            case UInt16(UInt8(ascii: "\n")), UInt16(UInt8(ascii: "\r")): break reading
            case UInt16(UInt8(ascii: " ")), UInt16(UInt8(ascii: "\t")), UInt16(UInt8(ascii: ">")): break
            case UInt16(UInt8(ascii: "|")): hasBar = true
            case UInt16(UInt8(ascii: "-")): hasDash = true
            case UInt16(UInt8(ascii: ":")): hasOther = true
            case let unit:
                line.startsWithBracket = unit == UInt16(UInt8(ascii: "[")) && !hasBar && !hasDash && !hasOther
                line.startsWithTag = unit == UInt16(UInt8(ascii: "<")) && !hasBar && !hasDash && !hasOther
                line.isBlank = false
                return line
            }
            location += 1
        }
        line.isBlank = !hasBar && !hasDash && !hasOther
        line.isDelimiterRow = hasBar && hasDash
        return line
    }
}
