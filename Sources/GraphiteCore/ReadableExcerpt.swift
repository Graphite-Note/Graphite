/**
 * File: ReadableExcerpt.swift
 * ---------------------------
 * Layer: Core
 * Description: A search excerpt as text to read: links as their link text, no Markdown markers or table pipes, with
 *              the matched words still marked.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 14/12/2026
 */

import Foundation

extension SearchMatch {
    /// The excerpt as a reader sees the line, as the phone's backlinks list draws it: `[[Recipes]]` reads "Recipes",
    /// `[[Recipes|my recipes]]` "my recipes", `[text](address)` "text", a table row's cells are set apart by a dot
    /// rather than pipes, and emphasis, code, highlight and strikethrough markers, list, quote and heading markers are
    /// gone. A picture's size (`![[Plate.png|360]]`) reads as the picture's name, and a property's quoted value
    /// (`cover: "[[Plate.png]]"`) loses its quotes. A marked word inside a link marks the whole link text. Location and
    /// length in the note are unchanged. Inline and display math on one line (`$f_s/2$`) shows its source without the
    /// dollar signs: a search result is plain text, which cannot draw a formula.
    public func readableExcerpt() -> SearchMatch {
        let edits = ReadableExcerptEdits.edits(in: excerpt as NSString)
        guard !edits.isEmpty else { return self }
        let text = NSMutableString(string: excerpt)
        for edit in edits.reversed() { text.replaceCharacters(in: NSRange(edit.sourceRange), with: edit.replacement) }
        var readable = text as String
        while readable.last?.isWhitespace == true { readable.removeLast() }
        let readableLength = (readable as NSString).length
        let ranges = highlightedRanges.compactMap { range -> Range<Int>? in
            let start = ReadableExcerptEdits.mappedOffset(range.lowerBound, through: edits, isEnd: false)
            let end = min(ReadableExcerptEdits.mappedOffset(range.upperBound, through: edits, isEnd: true), readableLength)
            return end > start ? start..<end : nil
        }
        return SearchMatch(excerpt: readable, highlightedRanges: ranges, location: location, length: length)
    }
}

/// One change of an excerpt: the characters at `sourceRange` (UTF-16) become `replacement`.
struct ReadableExcerptEdit: Equatable {
    let sourceRange: Range<Int>
    let replacement: String
}

/// The patterns that find Markdown in an excerpt, in the order they claim characters (`ReadableExcerptEdits`).
enum ReadableExcerptPattern: String, StaticPatternSet {
    /// Math on one line, as Obsidian reads it: `$$…$$`, or `$…$` with no space after the first and none before the last
    /// dollar sign, and no digit after it (`costs $5 and $10` is no math). Group 1 or 2 is the source.
    case inlineMath = #"(?<![\\$])(?:\$\$([^$\n]+?)\$\$|\$(?=[^\s$])([^$\n]+?)(?<=[^\s\\])\$(?![\d$]))"#
    /// An embed or wikilink, its target, then its alias.
    case wikiLink = #"!?\[\[([^\[\]|]+?)(?:\|([^\[\]]+?))?\]\]"#
    /// The quotes around a property's whole value at the start of a line (`cover: "[[Plate.png]]"`).
    case propertyValueOpeningQuote = #"(?<=^[\p{L}\p{N}_][\p{L}\p{N}_ -]{0,60}:[ \t]{1,4})"(?=[^"\n]*"[ \t]*$)"#
    case propertyValueClosingQuote = #"(?<=^[\p{L}\p{N}_][\p{L}\p{N}_ -]{0,60}:[ \t]{1,4}"[^"\n]{0,500})"[ \t]*$"#
    /// A Markdown link or picture, its text.
    case markdownLink = #"!?\[([^\[\]]*)\]\([^()]*\)"#
    /// Line markers at the start: spaces, quote, heading, list and task markers.
    case lineMarkers = #"^\s*(?:>\s*)*(?:#{1,6}\s+|[-*+]\s+\[.\]\s+|[-*+]\s+|\d+[.)]\s+)?"#
    /// A table row's outer pipes.
    case tableEdgePipes = #"^\s*\|\s*|\s*\|\s*$"#
    /// The pipes between a table row's cells.
    case tableCellPipes = #"\s*\|\s*"#
    /// Paired markers (bold, highlight, strikethrough, inline code) and link brackets cut by the excerpt's ends.
    case pairedMarkers = #"\*\*|__|==|~~|`|\[\[|\]\]"#

    var options: NSRegularExpression.Options { [.anchorsMatchLines] }
}

enum ReadableExcerptEdits {
    /// Each pattern with the replacement for its match; a link's own `|` and `*` are the link's, not a table's or
    /// emphasis's, as the link claims them first.
    private static let passes: [(pattern: NSRegularExpression, replacement: @Sendable (NSTextCheckingResult, NSString) -> String)] = [
        // Math reads as its source, which a formula's own pipes and stars belong to.
        (ReadableExcerptPattern.inlineMath.compiled(), { match, text in
            text.substring(with: match.range(at: match.range(at: 1).location != NSNotFound ? 1 : 2))
        }),
        // The alias, else the target's name without its extension, with " > heading". An embed's alias that is only a
        // size is no text to read: the picture's name is.
        (ReadableExcerptPattern.wikiLink.compiled(), { match, text in
            if match.range(at: 2).location != NSNotFound {
                let alias = text.substring(with: match.range(at: 2))
                let isEmbed = text.character(at: match.range.location) == UInt16(UInt8(ascii: "!"))
                if !(isEmbed && isEmbedSize(alias)) { return alias }
            }
            return wikiLinkText(text.substring(with: match.range(at: 1)))
        }),
        (ReadableExcerptPattern.propertyValueOpeningQuote.compiled(), { _, _ in "" }),
        (ReadableExcerptPattern.propertyValueClosingQuote.compiled(), { _, _ in "" }),
        (ReadableExcerptPattern.markdownLink.compiled(), { match, text in text.substring(with: match.range(at: 1)) }),
        (ReadableExcerptPattern.lineMarkers.compiled(), { _, _ in "" }),
        (ReadableExcerptPattern.tableEdgePipes.compiled(), { _, _ in "" }),
        (ReadableExcerptPattern.tableCellPipes.compiled(), { _, _ in "  ·  " }),
        (ReadableExcerptPattern.pairedMarkers.compiled(), { _, _ in "" }),
    ]

    /// Whether an embed's alias is its width or its width and height (`360`, `360x200`), as Obsidian reads them.
    private static func isEmbedSize(_ alias: String) -> Bool {
        let parts = alias.trimmingCharacters(in: .whitespaces).split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        return (1...2).contains(parts.count) && parts.allSatisfy { part in !part.isEmpty && part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) }
    }

    private static func wikiLinkText(_ target: String) -> String {
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let name = ((String(parts[0]) as NSString).lastPathComponent as NSString).deletingPathExtension
        guard parts.count > 1 else { return name }
        let subpath = parts[1].replacingOccurrences(of: "#", with: " > ")
        return name.isEmpty ? subpath : name + " > " + subpath
    }

    /// The edits that make `text` readable, in order and never overlapping.
    static func edits(in text: NSString) -> [ReadableExcerptEdit] {
        var edits: [ReadableExcerptEdit] = []
        for pass in passes {
            for match in pass.pattern.matches(in: text as String, range: NSRange(location: 0, length: text.length)) where match.range.length > 0 {
                let range = match.range.location..<(match.range.location + match.range.length)
                guard !edits.contains(where: { edit in edit.sourceRange.overlaps(range) }) else { continue }
                let replacement = pass.replacement(match, text)
                if replacement as NSString != text.substring(with: match.range) as NSString {
                    edits.append(ReadableExcerptEdit(sourceRange: range, replacement: replacement))
                }
            }
        }
        return edits.sorted { leftEdit, rightEdit in leftEdit.sourceRange.lowerBound < rightEdit.sourceRange.lowerBound }
    }

    /// Where an offset of the excerpt lands after the edits. An offset inside an edit goes to the start of its
    /// replacement, or to its end for the end of a range, so a mark that touches a link covers its whole text.
    static func mappedOffset(_ offset: Int, through edits: [ReadableExcerptEdit], isEnd: Bool) -> Int {
        var shift = 0
        for edit in edits {
            let replacementLength = (edit.replacement as NSString).length
            if offset <= edit.sourceRange.lowerBound { break }
            if offset < edit.sourceRange.upperBound {
                let start = edit.sourceRange.lowerBound + shift
                return isEnd ? start + replacementLength : start
            }
            shift += replacementLength - edit.sourceRange.count
        }
        return offset + shift
    }
}
