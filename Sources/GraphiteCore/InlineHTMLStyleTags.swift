/**
 * File: InlineHTMLStyleTags.swift
 * -------------------------------
 * Layer: Core
 * Description: The HTML tags of a note that draw their text smaller, larger or in a colour, paired as Obsidian draws them,
 *              for the reading view and Live Preview's editor alike.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// The tags of a text that give their text a size or a colour (`<span>`, `<font>`, `<small>`,
/// `<big>`, and `<div>`, `<p>`, `<center>` opened and closed on one line), paired as Obsidian
/// draws them. A blank line closes every tag, as each paragraph is drawn on its own. A block
/// tag alone on a line before a blank line is a wrapper around the blocks after it, which
/// Obsidian draws as a section of its own; a block tag that opens an HTML block over several
/// lines stays as written, its closing tag too. Tags in code, in HTML comments and after a backslash are text.
/// The reading view replaces the tags (`ReadingInlineHTML`); Live Preview's editor sizes and
/// colours the text and hides the tags while the cursor is away (`MarkdownTextStyler`).
public struct InlineHTMLStyleTags: Equatable, Sendable {
    /// An opening tag and its closing tag, with the look they give the text between them.
    public struct Element: Equatable, Sendable {
        public let openingTagRange: NSRange
        public let closingTagRange: NSRange
        let style: ReadingInlineHTMLStyle

        /// The factor the text's font is scaled by; nil keeps its size.
        public var fontScale: Double? { style.fontScale }
        /// `#rrggbb` or `#rrggbbaa`; nil keeps its colour.
        public var colorHex: String? { style.colorHex }
        public var contentRange: NSRange {
            NSRange(location: NSMaxRange(openingTagRange), length: closingTagRange.location - NSMaxRange(openingTagRange))
        }
    }

    /// How each tag found here starts, opening or closing: a text without any of them holds no such tag.
    public static let tagStarts = ["span", "font", "small", "big", "div", "p", "center"].flatMap { name in ["<" + name, "</" + name] }

    /// The pairs, in the order they close.
    public let elements: [Element]
    /// Block tags alone on a line before a blank line (`<div style="font-size: 80%">` over a table).
    public let wrapperTagRanges: [NSRange]
    /// Inline tags with no partner in their paragraph, which the reading view hides.
    let unpairedTagRanges: [NSRange]

    private static let tagPattern = InlineHTMLStyleTagsPattern.tag.compiled()
    /// The tags that open a block of HTML: their size and colour count only on one line.
    private static let blockTagNames: Set<String> = ["div", "p", "center"]

    /// An opening tag not closed yet.
    private struct OpenTag {
        let name: String
        let range: NSRange
        let style: ReadingInlineHTMLStyle
        var isBlockTag: Bool { InlineHTMLStyleTags.blockTagNames.contains(name) }
    }

    /// The tags paired so far, and those still open, as the text is read from its start.
    private struct Pairing {
        let text: NSString
        var elements: [Element] = [], wrappers: [NSRange] = [], unpaired: [NSRange] = []
        var openTags: [OpenTag] = []

        /// Closes every tag still open, as a blank line does.
        mutating func closeAll() {
            unpaired += openTags.filter { openTag in !openTag.isBlockTag }.map(\.range)
            openTags.removeAll()
        }

        mutating func open(_ name: String, attributes: String, at range: NSRange) {
            if blockTagNames.contains(name), isAloneBeforeBlankLine(range, in: text) {
                wrappers.append(range)
            } else {
                openTags.append(OpenTag(name: name, range: range, style: .style(ofTag: name, attributes: attributes)))
            }
        }

        mutating func close(_ name: String, at range: NSRange) {
            guard let openIndex = openTags.lastIndex(where: { openTag in openTag.name == name }) else {
                if !blockTagNames.contains(name) {
                    unpaired.append(range)
                } else if isAloneBeforeBlankLine(range, in: text) {
                    wrappers.append(range)
                }
                return
            }
            let openTag = openTags[openIndex]
            // Tags opened inside this one and never closed end with it.
            unpaired += openTags[(openIndex + 1)...].filter { skipped in !skipped.isBlockTag }.map(\.range)
            openTags.removeSubrange(openIndex...)
            let between = NSRange(location: NSMaxRange(openTag.range), length: range.location - NSMaxRange(openTag.range))
            // A block tag over several lines opens an HTML block, which stays as written.
            guard !openTag.isBlockTag || text.range(of: "\n", options: .literal, range: between).location == NSNotFound else { return }
            elements.append(Element(openingTagRange: openTag.range, closingTagRange: range, style: openTag.style))
        }
    }

    public static func found(in text: NSString) -> InlineHTMLStyleTags {
        var pairing = Pairing(text: text)
        if text.range(of: "<", options: .literal).location != NSNotFound {
            let matches = tagsOutsideCodeAndComments(in: text)
            var previousEnd = 0
            for match in matches {
                if containsBlankLine(in: text, from: previousEnd, to: match.range.location) { pairing.closeAll() }
                previousEnd = NSMaxRange(match.range)
                if MarkdownLinkSyntax.isEscaped(match.range.location, in: text) { continue }
                if match.range(at: 1).location != NSNotFound {
                    let attributes = match.range(at: 2).location == NSNotFound ? "" : text.substring(with: match.range(at: 2))
                    pairing.open(text.substring(with: match.range(at: 1)).lowercased(), attributes: attributes, at: match.range)
                } else {
                    pairing.close(text.substring(with: match.range(at: 3)).lowercased(), at: match.range)
                }
            }
            pairing.closeAll()
        }
        return InlineHTMLStyleTags(elements: pairing.elements, wrapperTagRanges: pairing.wrappers, unpairedTagRanges: pairing.unpaired)
    }

    /// The tags of `text`, those in code and in comments left out.
    private static func tagsOutsideCodeAndComments(in text: NSString) -> [NSTextCheckingResult] {
        let matches = tagPattern.matches(in: text as String, range: NSRange(location: 0, length: text.length))
        guard !matches.isEmpty else { return [] }
        var codeRanges = MarkdownCodeRanges.rangeSet(in: text)
        guard HTMLCommentsOnALine.mayHoldAny(in: text) else { return matches.filter { match in !codeRanges.intersects(match.range) } }
        let comments = SortedRangeSet(HTMLCommentsOnALine.ranges(in: text, codeRanges: codeRanges)
            + HTMLCommentsOverLines.ranges(in: text as String, outside: []))
        if comments.intervals.contains(where: codeRanges.intersects) {
            codeRanges = HTMLCommentsOnALine.codeRanges(in: text, outside: comments.intervals)
        }
        return matches.filter { match in !codeRanges.intersects(match.range) && !comments.intersects(match.range) }
    }

    /// Whether a line with only spaces and tabs lies between `start` and `end`.
    static func containsBlankLine(in text: NSString, from start: Int, to end: Int) -> Bool {
        var lineHasText = true
        for offset in start..<max(start, end) {
            switch text.character(at: offset) {
            case 0x0A:
                if !lineHasText { return true }
                lineHasText = false
            case 0x20, 0x09, 0x0D: continue
            default: lineHasText = true
            }
        }
        return false
    }

    /// Whether the tag at `range` is all its line holds, and the next line is blank or there is none.
    private static func isAloneBeforeBlankLine(_ range: NSRange, in text: NSString) -> Bool {
        // Read outward from the tag: a long line of many tags is not read whole for each.
        var before = range.location
        while before > 0, text.character(at: before - 1) != 0x0A {
            guard isSpace(text.character(at: before - 1)) else { return false }
            before -= 1
        }
        var lineBreakCount = 0
        for offset in NSMaxRange(range)..<max(NSMaxRange(range), text.length) {
            let character = text.character(at: offset)
            guard isSpace(character) || character == 0x0A else { return false }
            if character == 0x0A { lineBreakCount += 1 }
            if lineBreakCount == 2 { return true }
        }
        return true
    }

    private static func isSpace(_ character: unichar) -> Bool { character == 0x20 || character == 0x09 || character == 0x0D }
}

/// The constant patterns of `InlineHTMLStyleTags`; `StaticPatternTests` compiles every case.
enum InlineHTMLStyleTagsPattern: String, StaticPatternSet {
    /// An opening tag with its attributes (groups 1 and 2), or a closing tag (group 3).
    case tag = #"<(span|font|small|big|div|p|center)(?:\h+([^<>\n]*))?>|</(span|font|small|big|div|p|center)\h*>"#

    var options: NSRegularExpression.Options { [.caseInsensitive] }
}
