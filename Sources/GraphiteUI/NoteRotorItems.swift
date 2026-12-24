/**
 * File: NoteRotorItems.swift
 * --------------------------
 * Layer: UI
 * Description: The places VoiceOver's Headings and Links rotors move to in a note's text, found from the note as written, and
 *              which of them comes next or before from where the rotor is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation
import GraphiteCore

/// The headings and links of a note as VoiceOver's rotors list them. A rotor is asked for one step at a time, by a flick, so
/// the ranges are found when it is asked and never kept: they would be wrong after the next keystroke.
enum NoteRotorItems {
    /// The lines of the note that are headings with text (`#` markers included, the line ending not), in order. A line written in
    /// a fenced code block or in the frontmatter is not a heading.
    static func headingRanges(in text: NSString) -> [NSRange] {
        let source = FormulaFences.hidden(in: text as String) as NSString
        var ranges: [NSRange] = []
        var fences = CodeFenceTracker()
        var location = FrontmatterLocator.length(in: source)
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let contentRange = contentRange(of: lineRange, in: source)
            let line = source.substring(with: contentRange)
            if !fences.isCodeLine(untrimmedLine: line), MarkdownHeadingSyntax.level(of: line) != nil, hasText(line) {
                ranges.append(contentRange)
            }
            location = NSMaxRange(lineRange)
        }
        return ranges
    }

    /// The links of the note written as a wikilink, a Markdown link or a bare web address (brackets included), in order,
    /// without those written in code, math or the frontmatter. Embeds are pictures and notes, not links.
    static func linkRanges(in source: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var location = FrontmatterLocator.length(in: source)
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let contentRange = contentRange(of: lineRange, in: source)
            ranges += linkRanges(inLine: source.substring(with: contentRange), startingAt: contentRange.location, of: source)
            location = NSMaxRange(lineRange)
        }
        return ranges
    }

    /// The step a rotor takes from `current` (nil when it is on none of the items): the first of `ranges` that starts after it
    /// going `forward`, or the last that starts before it going back. Nil at the end of the note.
    static func range(in ranges: [NSRange], from current: NSRange?, forward: Bool) -> NSRange? {
        guard let current else { return forward ? ranges.first : ranges.last }
        return forward ? ranges.first { range in range.location > current.location }
            : ranges.last { range in range.location < current.location }
    }

    // MARK: Lines

    private static let openingBracket = UInt16(UInt8(ascii: "["))

    private static func linkRanges(inLine line: String, startingAt lineStart: Int, of source: NSString) -> [NSRange] {
        let lineText = line as NSString
        guard lineText.range(of: "[").location != NSNotFound || lineText.range(of: "://").location != NSNotFound
                || lineText.range(of: "www.", options: .caseInsensitive).location != NSNotFound else { return [] }
        var candidates = (0..<lineText.length).filter { index in lineText.character(at: index) == openingBracket }
        candidates += WebAddressSyntax.addresses(in: lineText, range: NSRange(location: 0, length: lineText.length)).map { address in address.range.location }
        var ranges: [NSRange] = []
        var coveredUntil = 0
        for candidate in candidates.sorted() where candidate >= coveredUntil {
            guard let located = LinkLocator.locatedLink(in: line, at: candidate, includesEnd: false), located.range.location == candidate,
                  !LivePreviewTapTargets.isInsideCode(lineStart + candidate, in: source) else { continue }
            ranges.append(NSRange(location: lineStart + located.range.location, length: located.range.length))
            coveredUntil = NSMaxRange(located.range)
        }
        return ranges
    }

    /// Whether a heading line says something: a `#` run alone is a heading with nothing to read.
    private static func hasText(_ headingLine: String) -> Bool {
        headingLine.contains { character in character != "#" && !character.isWhitespace }
    }

    /// A line without its line ending.
    private static func contentRange(of lineRange: NSRange, in source: NSString) -> NSRange {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location, let last = Unicode.Scalar(source.character(at: end - 1)), last == "\n" || last == "\r" { end -= 1 }
        return NSRange(location: lineRange.location, length: end - lineRange.location)
    }
}
