/**
 * File: MarkdownWrittenLinks.swift
 * --------------------------------
 * Layer: Core
 * Description: Where the Markdown links of a note are written, for the links the parser gives no sure place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Where the Markdown links and pictures of a note are written, by their destination.
///
/// The parser gives no place to the links of a paragraph with a table right under it, and a wrong one in the table's header, in
/// a row indented otherwise than the header, after an escaped `\|` and in a paragraph that starts with link definitions. A
/// rename never rewrites a link without its place, so it left these broken. Once every link with a sure place is taken, those
/// left in the text are the misplaced ones, in the same order.
struct MarkdownWrittenLinks {
    private struct Address: Hashable {
        let destination: String
        let isImage: Bool
    }

    private static let backslash = UInt16(UInt8(ascii: "\\")), openingBracket = UInt16(UInt8(ascii: "["))
    private static let closingBracket = UInt16(UInt8(ascii: "]")), openingParenthesis = UInt16(UInt8(ascii: "("))
    private static let lessThan = UInt16(UInt8(ascii: "<")), greaterThan = UInt16(UInt8(ascii: ">"))
    /// The brackets followed into one another, and the length of a destination with its title: both bound the work in a note
    /// of thousands of brackets.
    private static let maximumOpenBrackets = 32
    private static let maximumDestinationLength = 4_096
    /// The longest label a reference may have, as CommonMark limits it.
    private static let maximumLabelLength = 999
    /// The definitions followed for one label. More are no real note's, and each reference is kept once for every one.
    private static let maximumDestinationsOfLabel = 8

    /// Last link first, so the next one is taken off the end.
    private var rangesByAddress: [Address: [NSRange]] = [:]
    /// The references of each label, without its capitals.
    private var referencesByLabel: [String: [(range: NSRange, isImage: Bool)]] = [:]

    /// - Parameter code: Where the text holds code or HTML, whose links are text.
    init(in text: NSString, outside code: SortedRangeSet) {
        let units = Array((text as String).utf16)
        let destinationsByLabel = Self.destinationsByLabel(in: text, outside: code)
        var openBrackets: [Int] = []
        var codeIndex = 0
        var location = 0
        while location < units.count {
            while codeIndex < code.intervals.count, NSMaxRange(code.intervals[codeIndex]) <= location { codeIndex += 1 }
            if codeIndex < code.intervals.count, code.intervals[codeIndex].location <= location {
                location = NSMaxRange(code.intervals[codeIndex])
                continue
            }
            var nextLocation = location + 1
            switch units[location] {
            case Self.backslash:
                nextLocation += 1
            case Self.openingBracket:
                if openBrackets.count == Self.maximumOpenBrackets { openBrackets.removeFirst() }
                openBrackets.append(location)
            case Self.closingBracket:
                guard let opening = openBrackets.popLast() else { break }
                nextLocation = addLink(from: opening, closedAt: location, in: text, units: units, destinationsByLabel: destinationsByLabel) ?? nextLocation
            case Self.lessThan:
                if let end = Self.endOfAutolink(startingAt: location, in: units) {
                    add(to: text.substring(with: NSRange(location: location + 1, length: end - location - 2)), from: location, end: end, in: text)
                    nextLocation = end
                }
            default:
                break
            }
            location = nextLocation
        }
        rangesByAddress = rangesByAddress.mapValues { ranges in ranges.sorted { left, right in left.location > right.location } }
    }

    /// Keeps the link or reference whose brackets open at `opening` and close at `closing`. Returns where reading goes on after
    /// a reference: the label of `[text][label]` is no link of its own.
    private mutating func addLink(from opening: Int, closedAt closing: Int, in text: NSString, units: [UInt16],
                                  destinationsByLabel: [String: [String]]) -> Int? {
        if closing + 1 < units.count, units[closing + 1] == Self.openingParenthesis,
           let link = MarkdownLinkSyntax.inlineLink(in: text, openingBracket: opening, limit: min(units.count, closing + Self.maximumDestinationLength)) {
            add(to: Self.destination(written: text.substring(with: link.destinationRange)), from: opening, end: NSMaxRange(link.range), in: text)
            return nil
        }
        guard !destinationsByLabel.isEmpty,
              let reference = Self.reference(from: opening, closedAt: closing, in: units, definedLabels: destinationsByLabel) else { return nil }
        for destination in reference.destinations {
            let written = add(to: destination, from: opening, end: reference.end, in: text)
            if destination == reference.destinations.first { referencesByLabel[reference.label, default: []].append(written) }
        }
        return reference.end
    }

    /// Keeps the link to `destination` whose brackets open at `opening`, with the `!` before them where it is a picture.
    @discardableResult
    private mutating func add(to destination: String, from opening: Int, end: Int, in text: NSString) -> (range: NSRange, isImage: Bool) {
        let isImage = opening > 0 && text.character(at: opening - 1) == MarkdownLinkSyntax.exclamationMark
            && !MarkdownLinkSyntax.isEscaped(opening - 1, in: text)
        let start = isImage ? opening - 1 : opening
        let range = NSRange(location: start, length: end - start)
        rangesByAddress[Address(destination: destination, isImage: isImage), default: []].append(range)
        return (range, isImage)
    }

    /// The end of the web address written `<https://…>` that starts at `start`, or nil when none does.
    private static func endOfAutolink(startingAt start: Int, in units: [UInt16]) -> Int? {
        let end = units[(start + 1)...].prefix(maximumDestinationLength).firstIndex { unit in unit <= 0x20 || unit == lessThan || unit == greaterThan }
        guard let end, units[end] == greaterThan, units[start..<end].contains(UInt16(UInt8(ascii: ":"))) else { return nil }
        return end + 1
    }

    /// The references to the definitions a paragraph with a table right under it starts with. The parser takes such a paragraph
    /// for text, so these are links it does not know.
    ///
    /// - Parameter paragraphs: The lines of these paragraphs, their tables included.
    func references(toDefinitionsAboveTables paragraphs: [NSRange], in text: NSString) -> [(range: NSRange, destination: String, isImage: Bool)] {
        var found: [(range: NSRange, destination: String, isImage: Bool)] = []
        for paragraph in paragraphs {
            var nextLineStart = paragraph.location
            for definition in NoteLinkScanner.definitions(in: text, range: paragraph, outside: SortedRangeSet()) {
                // Under other text, a definition is text too.
                guard text.lineRange(for: NSRange(location: definition.range.location, length: 0)).location == nextLineStart else { break }
                nextLineStart = NSMaxRange(text.lineRange(for: definition.range))
                for reference in referencesByLabel[Self.foldedLabel(definition.label)] ?? [] {
                    found.append((reference.range, definition.destination, reference.isImage))
                }
            }
        }
        return found
    }

    /// Where each label may lead that the note defines, each place once. The first of equal definitions counts, but a line
    /// that only looks like one, as under other text, may come before it.
    static func destinationsByLabel(in text: NSString, outside code: SortedRangeSet) -> [String: [String]] {
        var destinationsByLabel: [String: [String]] = [:]
        for definition in NoteLinkScanner.definitions(in: text, range: NSRange(location: 0, length: text.length), outside: code) {
            let label = foldedLabel(definition.label)
            let destinations = destinationsByLabel[label] ?? []
            guard destinations.count < maximumDestinationsOfLabel, !destinations.contains(definition.destination) else { continue }
            destinationsByLabel[label] = destinations + [definition.destination]
        }
        return destinationsByLabel
    }

    /// The first written link to `destination` that is not in `takenRanges` and was not given before.
    mutating func takeRange(to destination: String, isImage: Bool, except takenRanges: Set<NSRange>) -> NSRange? {
        let address = Address(destination: destination, isImage: isImage)
        while let range = rangesByAddress[address]?.popLast() {
            if !takenRanges.contains(range) { return range }
        }
        return nil
    }

    /// A destination as the parser gives it: without its angle brackets, its backslash escapes and `&amp;`.
    static func destination(written: String) -> String {
        let destination = written.hasPrefix("<") && written.hasSuffix(">") ? String(written.dropFirst().dropLast()) : written
        return MarkdownLinkSource.unescaped(destination).replacingOccurrences(of: "&amp;", with: "&")
    }

    /// The reference `[text][label]`, `[label][]` or `[label]` whose first brackets are at `opening` and `closing`.
    private static func reference(from opening: Int, closedAt closing: Int, in units: [UInt16],
                                  definedLabels destinationsByLabel: [String: [String]]) -> (label: String, destinations: [String], end: Int)? {
        func reference(labelledFrom start: Int, to labelEnd: Int, endingAt end: Int) -> (label: String, destinations: [String], end: Int)? {
            guard labelEnd > start, labelEnd - start <= maximumLabelLength else { return nil }
            let label = foldedLabel(String(decoding: units[start..<labelEnd], as: UTF16.self))
            return destinationsByLabel[label].map { destinations in (label, destinations, end) }
        }
        if closing + 1 < units.count, units[closing + 1] == openingBracket,
           let labelEnd = units[(closing + 2)...].prefix(maximumLabelLength + 1).firstIndex(of: closingBracket) {
            if labelEnd == closing + 2 { return reference(labelledFrom: opening + 1, to: closing, endingAt: labelEnd + 1) }
            return reference(labelledFrom: closing + 2, to: labelEnd, endingAt: labelEnd + 1)
        }
        // `[label]: Note.md` is the definition itself.
        if closing + 1 < units.count, units[closing + 1] == UInt16(UInt8(ascii: ":")) { return nil }
        return reference(labelledFrom: opening + 1, to: closing, endingAt: closing + 1)
    }

    /// Labels match whatever their capitals and the length of their spaces.
    static func foldedLabel(_ label: String) -> String {
        label.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
