/**
 * File: HTMLCommentsOnALine.swift
 * -------------------------------
 * Layer: Core
 * Description: Finds HTML comments written whole on one line, and the code of a text whose backticks in comments are not code's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// HTML comments (`<!-- … -->`) that open and close on one line; those over several lines are `HTMLCommentsOverLines`'.
/// Of a comment and a code span that overlap the one that starts first counts, as in CommonMark: a marker in code
/// (`` `<!--` ``) is text, and a backtick in a comment opens no code. A marker after a backslash (`\<!--`) is text too, as a tag is.
enum HTMLCommentsOnALine {
    private static let opening = "<!--", closing = "-->"

    /// Whether `text` may hold a comment.
    static func mayHoldAny(in text: NSString) -> Bool { text.range(of: opening, options: .literal).location != NSNotFound }

    /// The comments of `text` outside code, markers included, in order. `codeRanges` are those of the text as it is
    /// written (`MarkdownCodeRanges`). Each line is read once, however many comments are left open on it.
    static func ranges(in text: NSString, codeRanges: SortedRangeSet) -> [NSRange] {
        var ranges: [NSRange] = []
        var searchStart = 0
        while let opening = location(of: opening, in: text, from: searchStart, to: text.length) {
            let lineBreakBefore = text.range(of: "\n", options: [.literal, .backwards], range: NSRange(location: searchStart, length: opening - searchStart))
            let lineStart = lineBreakBefore.location == NSNotFound ? searchStart : NSMaxRange(lineBreakBefore)
            let lineEnd = location(of: "\n", in: text, from: opening, to: text.length) ?? text.length
            let line = NSRange(location: lineStart, length: lineEnd - lineStart)
            searchStart = lineEnd
            // A line of a code block.
            if codeRanges.contains(line) { continue }
            ranges += self.ranges(inLine: line, of: text, from: opening)
        }
        return ranges
    }

    private static func ranges(inLine line: NSRange, of text: NSString, from firstOpening: Int) -> [NSRange] {
        let lineEnd = NSMaxRange(line)
        guard location(of: closing, in: text, from: firstOpening, to: lineEnd) != nil else { return [] }
        let wikilinkAliases = MarkdownSemantics.wikilinkAliases(in: text, range: line)
        var codeSpans = MarkdownCodeRanges.CodeSpanSearch(in: text, range: line)
        func nextCodeSpan() -> NSRange? {
            while let span = codeSpans.next()?.range { if !wikilinkAliases.contains(span) { return span } }
            return nil
        }
        var ranges: [NSRange] = []
        var codeSpan = nextCodeSpan()
        var searchStart = firstOpening
        while let start = location(of: opening, in: text, from: searchStart, to: lineEnd) {
            while let span = codeSpan, NSMaxRange(span) <= start { codeSpan = nextCodeSpan() }
            if let span = codeSpan, span.location < start {
                searchStart = NSMaxRange(span)
                continue
            }
            if MarkdownLinkSyntax.isEscaped(start, in: text) {
                searchStart = start + opening.utf16.count
                continue
            }
            // `<!-->` and `<!--->` are whole comments. Where no marker closes this one, none closes a later one.
            guard let closingStart = location(of: closing, in: text, from: start + 2, to: lineEnd) else { return ranges }
            searchStart = closingStart + closing.utf16.count
            ranges.append(NSRange(location: start, length: searchStart - start))
            if let span = codeSpan, span.location < searchStart {
                codeSpans.searchStart = searchStart
                codeSpan = nextCodeSpan()
            }
        }
        return ranges
    }

    /// The code of `text` with `comments` read as words: what is written in them opens no code.
    static func codeRanges(in text: NSString, outside comments: [NSRange]) -> SortedRangeSet {
        guard !comments.isEmpty else { return MarkdownCodeRanges.rangeSet(in: text) }
        let textWithoutComments = NSMutableString(string: text)
        for comment in comments {
            let words = (comment.location..<NSMaxRange(comment)).map { location -> unichar in
                let character = text.character(at: location)
                return character == 0x0A || character == 0x0D ? character : 0x78
            }
            textWithoutComments.replaceCharacters(in: comment, with: String(utf16CodeUnits: words, count: words.count))
        }
        return MarkdownCodeRanges.rangeSet(in: textWithoutComments)
    }

    private static func location(of marker: String, in text: NSString, from start: Int, to end: Int) -> Int? {
        guard start < end else { return nil }
        let location = text.range(of: marker, options: .literal, range: NSRange(location: start, length: end - start)).location
        return location == NSNotFound ? nil : location
    }
}
