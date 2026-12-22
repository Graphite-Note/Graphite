/**
 * File: ReadableExcerpt.swift
 * ---------------------------
 * Layer: Core
 * Description: A search excerpt as text to read: links as their link text, no Markdown markers or table pipes, with
 *              the matched words still marked, and a match in a link's hidden target shown beside the link's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation

extension SearchMatch {
    /// The excerpt as a reader sees the line, as the phone's backlinks list draws it: `[[Recipes]]` reads "Recipes",
    /// `[[Recipes|my recipes]]` "my recipes", `[text](address)` "text", a table row's cells are set apart by a dot
    /// rather than pipes, and emphasis, code, highlight and strikethrough markers, list, quote and heading markers are
    /// gone. A picture's size (`![[Plate.png|360]]`) reads as the picture's name, and a property's quoted value
    /// (`cover: "[[Plate.png]]"`) loses its quotes. Only the marked words are marked, inside a link's text too, and a mark
    /// over a whole link marks all of its text. A marked word the link's text hides is shown after it: "sampling" in
    /// `[[Sampling theorem|this note]]` reads "this note (Sampling theorem)". Location and length in the note are
    /// unchanged. Inline and display math on one line (`$f_s/2$`) shows its source without the
    /// dollar signs: a search result is plain text, which cannot draw a formula.
    public func readableExcerpt() -> SearchMatch {
        let edits = ReadableExcerptEdits.edits(in: excerpt as NSString, marks: highlightedRanges)
        guard !edits.isEmpty else { return self }
        let text = NSMutableString(string: excerpt)
        for edit in edits.reversed() { text.replaceCharacters(in: NSRange(edit.sourceRange), with: edit.replacement) }
        var readable = text as String
        while readable.last?.isWhitespace == true { readable.removeLast() }
        let readableLength = (readable as NSString).length
        let ranges = highlightedRanges.compactMap { range -> Range<Int>? in
            guard let mapped = ReadableExcerptEdits.mappedRange(range, through: edits) else { return nil }
            let end = min(mapped.upperBound, readableLength)
            return end > mapped.lowerBound ? mapped.lowerBound..<end : nil
        }
        return SearchMatch(excerpt: readable, highlightedRanges: ranges, location: location, length: length)
    }
}

/// Text an edit puts in the excerpt, and the characters of the excerpt (UTF-16) it stands for; none for added punctuation.
struct ReadableExcerptPiece: Equatable {
    let text: String
    let sourceRange: Range<Int>?

    var length: Int { (text as NSString).length }

    /// The part of `text` that `mark`, a range of the excerpt, marks: the same characters where the text is the
    /// excerpt's own, all of it where the text was rewritten (a formula without its dollar signs), nil where it marks none.
    func marked(by mark: Range<Int>) -> Range<Int>? {
        guard let sourceRange, sourceRange.overlaps(mark) else { return nil }
        guard sourceRange.count == length else { return 0..<length }
        let shared = sourceRange.clamped(to: mark)
        return (shared.lowerBound - sourceRange.lowerBound)..<(shared.upperBound - sourceRange.lowerBound)
    }
}

/// One change of an excerpt: the characters at `sourceRange` (UTF-16) become the text of `pieces`.
struct ReadableExcerptEdit: Equatable {
    let sourceRange: Range<Int>
    let pieces: [ReadableExcerptPiece]

    var replacement: String { pieces.map(\.text).joined() }

    /// The part of `replacement` that `mark` marks, nil where it marks only what the edit takes away.
    func marked(by mark: Range<Int>) -> Range<Int>? {
        var pieceStart = 0
        var marked: Range<Int>?
        for piece in pieces {
            if let part = piece.marked(by: mark) {
                let start = pieceStart + part.lowerBound, end = pieceStart + part.upperBound
                marked = min(marked?.lowerBound ?? start, start)..<max(marked?.upperBound ?? end, end)
            }
            pieceStart += piece.length
        }
        return marked
    }
}

/// The patterns that find Markdown in an excerpt, in the order they claim characters (`ReadableExcerptEdits`).
enum ReadableExcerptPattern: String, StaticPatternSet {
    /// Math on one line, as Obsidian reads it: `$$…$$`, or `$…$` with no space after the first and none before the last
    /// dollar sign, and no digit after it (`costs $5 and $10` is no math). Group 1 or 2 is the source.
    case inlineMath = #"(?<![\\$])(?:\$\$([^$\n]+?)\$\$|\$(?=[^\s$])([^$\n]+?)(?<=[^\s\\])\$(?![\d$]))"#
    /// An embed or wikilink, its target, then its alias. A table's cell writes the pipe between them as `\|`.
    case wikiLink = #"!?\[\[([^\[\]|]+?)(?:\\?\|([^\[\]]+?))?\]\]"#
    /// The quotes around a property's whole value at the start of a line (`cover: "[[Plate.png]]"`).
    case propertyValueOpeningQuote = #"(?<=^[\p{L}\p{N}_][\p{L}\p{N}_ -]{0,60}:[ \t]{1,4})"(?=[^"\n]*"[ \t]*$)"#
    case propertyValueClosingQuote = #"(?<=^[\p{L}\p{N}_][\p{L}\p{N}_ -]{0,60}:[ \t]{1,4}"[^"\n]{0,500})"[ \t]*$"#
    /// A Markdown link or picture, its text, then its address.
    case markdownLink = #"!?\[([^\[\]]*)\]\(([^()]*)\)"#
    /// Line markers at the start: spaces, quote, heading, list and task markers.
    case lineMarkers = #"^\s*(?:>\s*)*(?:#{1,6}\s+|[-*+]\s+\[.\]\s+|[-*+]\s+|\d+[.)]\s+)?"#
    /// A pipe written as text, which separates no cells.
    case escapedPipe = #"\\\|"#
    /// A table row's outer pipes.
    case tableEdgePipes = #"^\s*\|\s*|\s*\|\s*$"#
    /// The pipes between a table row's cells.
    case tableCellPipes = #"\s*\|\s*"#
    /// Paired markers (bold, highlight, strikethrough, inline code) and link brackets cut by the excerpt's ends.
    case pairedMarkers = #"\*\*|__|==|~~|`|\[\[|\]\]"#

    var options: NSRegularExpression.Options { [.anchorsMatchLines] }
}

enum ReadableExcerptEdits {
    /// What a pass reads: a match of its pattern, the excerpt, and the excerpt's marked ranges.
    private struct Occurrence {
        let match: NSTextCheckingResult
        let text: NSString
        let marks: [Range<Int>]

        /// The characters a group of the pattern matched, nil where it took no part.
        func range(ofGroup group: Int) -> Range<Int>? { Range(match.range(at: group)) }

        func piece(_ range: Range<Int>) -> ReadableExcerptPiece {
            ReadableExcerptPiece(text: text.substring(with: NSRange(range)), sourceRange: range)
        }

        /// Whether a mark is on `hidden` and none is on `shown`: nothing that matched would be seen. A link whose text
        /// shows a match stays short.
        func hidesTheMatch(in hidden: Range<Int>, showing shown: [ReadableExcerptPiece]) -> Bool {
            marks.contains { mark in mark.overlaps(hidden) } && !marks.contains { mark in shown.contains { piece in piece.marked(by: mark) != nil } }
        }
    }

    /// Each pattern with the text for its match; a link's own `|` and `*` are the link's, not a table's or
    /// emphasis's, as the link claims them first.
    private static let passes: [(pattern: NSRegularExpression, pieces: @Sendable (Occurrence) -> [ReadableExcerptPiece])] = [
        // Math reads as its source, which a formula's own pipes and stars belong to. A mark inside marks the formula.
        (ReadableExcerptPattern.inlineMath.compiled(), { occurrence in
            guard let source = occurrence.range(ofGroup: 1) ?? occurrence.range(ofGroup: 2) else { return [] }
            return [ReadableExcerptPiece(text: occurrence.piece(source).text, sourceRange: Range(occurrence.match.range))]
        }),
        (ReadableExcerptPattern.wikiLink.compiled(), wikiLinkPieces),
        (ReadableExcerptPattern.propertyValueOpeningQuote.compiled(), { _ in [] }),
        (ReadableExcerptPattern.propertyValueClosingQuote.compiled(), { _ in [] }),
        (ReadableExcerptPattern.markdownLink.compiled(), { occurrence in
            guard let linkText = occurrence.range(ofGroup: 1), let address = occurrence.range(ofGroup: 2) else { return [] }
            return pieces(showing: linkText, hiding: address, as: [occurrence.piece(address)], in: occurrence)
        }),
        (ReadableExcerptPattern.lineMarkers.compiled(), { _ in [] }),
        (ReadableExcerptPattern.escapedPipe.compiled(), { occurrence in
            [ReadableExcerptPiece(text: "|", sourceRange: Range(occurrence.match.range))]
        }),
        (ReadableExcerptPattern.tableEdgePipes.compiled(), { _ in [] }),
        (ReadableExcerptPattern.tableCellPipes.compiled(), { _ in [ReadableExcerptPiece(text: "  ·  ", sourceRange: nil)] }),
        (ReadableExcerptPattern.pairedMarkers.compiled(), { _ in [] }),
    ]

    /// The alias, else the target's name without its extension, with " > heading". An embed's alias that is only a
    /// size is no text to read: the picture's name is.
    @Sendable private static func wikiLinkPieces(_ occurrence: Occurrence) -> [ReadableExcerptPiece] {
        guard let target = occurrence.range(ofGroup: 1) else { return [] }
        let targetPieces = wikiLinkTargetPieces(target, in: occurrence)
        guard let alias = occurrence.range(ofGroup: 2) else { return targetPieces }
        let isEmbed = occurrence.text.character(at: occurrence.match.range.location) == UInt16(UInt8(ascii: "!"))
        if isEmbed && isEmbedSize(occurrence.piece(alias).text) { return targetPieces }
        return pieces(showing: alias, hiding: target, as: targetPieces, in: occurrence)
    }

    /// A link's text alone, or with what it hides in parentheses after it when a mark is there: the text marked in its
    /// place said that words matched which do not (seen 2026-12-21).
    private static func pieces(showing shown: Range<Int>, hiding hidden: Range<Int>, as hiddenPieces: [ReadableExcerptPiece],
                               in occurrence: Occurrence) -> [ReadableExcerptPiece] {
        let shownPiece = occurrence.piece(shown)
        guard occurrence.hidesTheMatch(in: hidden, showing: [shownPiece]) else { return [shownPiece] }
        guard !shown.isEmpty else { return hiddenPieces }
        return [shownPiece, ReadableExcerptPiece(text: " (", sourceRange: nil)] + hiddenPieces + [ReadableExcerptPiece(text: ")", sourceRange: nil)]
    }

    /// Whether an embed's alias is its width or its width and height (`360`, `360x200`), as Obsidian reads them.
    private static func isEmbedSize(_ alias: String) -> Bool {
        let parts = alias.trimmingCharacters(in: .whitespaces).split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        return (1...2).contains(parts.count) && parts.allSatisfy { part in !part.isEmpty && part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) }
    }

    /// "Recipes > Pasta" for `Cooking/Recipes.md#Pasta`, or the target as written when a mark is on what that leaves
    /// out, such as the folder.
    private static func wikiLinkTargetPieces(_ target: Range<Int>, in occurrence: Occurrence) -> [ReadableExcerptPiece] {
        let targetText = occurrence.piece(target).text as NSString
        let subpathMark = targetText.range(of: "#")
        let path = subpathMark.location == NSNotFound ? targetText as String : targetText.substring(to: subpathMark.location)
        let fileName = (path as NSString).lastPathComponent
        let name = (fileName as NSString).deletingPathExtension
        // The name begins where the path's last component does; a path that ends in a slash has its slash after the name.
        let nameRange = (path as NSString).range(of: fileName, options: .backwards)
        var pieces: [ReadableExcerptPiece] = []
        if !name.isEmpty, nameRange.location != NSNotFound {
            let nameStart = target.lowerBound + nameRange.location
            pieces.append(ReadableExcerptPiece(text: name, sourceRange: nameStart..<(nameStart + (name as NSString).length)))
        }
        if subpathMark.location != NSNotFound {
            var headingStart = target.lowerBound + NSMaxRange(subpathMark)
            for (position, heading) in targetText.substring(from: NSMaxRange(subpathMark)).components(separatedBy: "#").enumerated() {
                if position > 0 || !pieces.isEmpty { pieces.append(ReadableExcerptPiece(text: " > ", sourceRange: nil)) }
                let headingLength = (heading as NSString).length
                pieces.append(ReadableExcerptPiece(text: heading, sourceRange: headingStart..<(headingStart + headingLength)))
                headingStart += headingLength + 1
            }
        }
        return occurrence.hidesTheMatch(in: target, showing: pieces) ? [occurrence.piece(target)] : pieces
    }

    /// The edits that make `text` readable, in order and never overlapping. The words at `marks` stay to be seen.
    static func edits(in text: NSString, marks: [Range<Int>]) -> [ReadableExcerptEdit] {
        var edits: [ReadableExcerptEdit] = []
        for pass in passes {
            for match in pass.pattern.matches(in: text as String, range: NSRange(location: 0, length: text.length)) where match.range.length > 0 {
                let range = match.range.location..<(match.range.location + match.range.length)
                guard !edits.contains(where: { edit in edit.sourceRange.overlaps(range) }) else { continue }
                let edit = ReadableExcerptEdit(sourceRange: range, pieces: pass.pieces(Occurrence(match: match, text: text, marks: marks)))
                if edit.replacement as NSString != text.substring(with: match.range) as NSString { edits.append(edit) }
            }
        }
        return edits.sorted { leftEdit, rightEdit in leftEdit.sourceRange.lowerBound < rightEdit.sourceRange.lowerBound }
    }

    /// Where a marked range of the excerpt lands after the edits: from its first to its last character still shown, nil
    /// when none is.
    static func mappedRange(_ mark: Range<Int>, through edits: [ReadableExcerptEdit]) -> Range<Int>? {
        var start: Int?, end: Int?
        var shift = 0
        var unchangedStart = 0
        func take(_ part: Range<Int>, shiftedBy distance: Int) {
            guard !part.isEmpty else { return }
            start = start ?? part.lowerBound + distance
            end = part.upperBound + distance
        }
        for edit in edits {
            take((unchangedStart..<edit.sourceRange.lowerBound).clamped(to: mark), shiftedBy: shift)
            if let marked = edit.marked(by: mark) { take(marked, shiftedBy: edit.sourceRange.lowerBound + shift) }
            shift += (edit.replacement as NSString).length - edit.sourceRange.count
            unchangedStart = edit.sourceRange.upperBound
        }
        if mark.upperBound > unchangedStart { take(max(mark.lowerBound, unchangedStart)..<mark.upperBound, shiftedBy: shift) }
        guard let start, let end else { return nil }
        return start..<end
    }
}
