/**
 * File: HTMLCommentsOverLines.swift
 * ---------------------------------
 * Layer: Core
 * Description: Finds HTML comments written over several lines, which hide the headings, embeds and other blocks in them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// HTML comments (`<!-- … -->`) that run over several lines. Obsidian hides everything in one: a heading, an embed or a
/// formula in it is no block of the note. A comment on one line holds no block, and is hidden with the rest of the
/// text's HTML (`ReadingInlineHTML`).
///
/// As in CommonMark, a comment that starts its line, or the text of its list item, is a block: it goes on over blank lines
/// and headings to the end of the line that closes it, but not out of its quote or its list item. One after other text
/// belongs to a paragraph, and closes before a line that ends the paragraph: a blank line, a heading, a list item, a code
/// fence. Only a comment never closed differs: Obsidian hides the rest of the note, here it is left as written.
enum HTMLCommentsOverLines {
    /// The UTF-16 ranges of the comments in `markdown`, markers included, in order. A marker in code, after a backslash,
    /// or in one of the `%%` comments at `obsidianComments`, is text.
    static func ranges(in markdown: String, outside obsidianComments: [NSRange]) -> [NSRange] {
        guard leavesCommentOpenOnALine(markdown) else { return [] }
        let hiddenRanges = SortedRangeSet(obsidianComments)
        let lines = markdown.components(separatedBy: "\n")
        // Past the last closing marker no comment closes, so a note of unclosed ones is not read once per opening.
        guard let lastClosingLineIndex = lines.lastIndex(where: { line in ASCIIMarkerSearch.contains("-->", inLine: line) }) else { return [] }
        var ranges: [NSRange] = []
        var fenceTracker = CodeFenceTracker()
        var lineStart = 0
        var lineIndex = 0
        // Where on its line the last comment ended; zero on every other line.
        var searchStart = 0
        // The last comment left open and the line that ended its text: the same text's next one is left open too.
        var lastLeftOpen: (place: Place, endLineIndex: Int)?
        while lineIndex < lastClosingLineIndex {
            let line = lines[lineIndex]
            // In a comment a fence is hidden text, so it neither opens nor closes code.
            let startsInComment = searchStart > 0 || hiddenRanges.intersects(NSRange(location: lineStart, length: 1))
            // The tracker ends a list item at a line that is not indented, so it is not given one that goes on with the item.
            if startsInComment || goesOnWithListItem(lineAt: lineIndex, of: lines, in: fenceTracker) || !fenceTracker.isCodeLine(quotedLine: line),
               let opening = openingLeftOpen(in: line, from: searchStart, lineStart: lineStart, hiddenRanges: hiddenRanges,
                                             containerColumn: fenceTracker.containerColumn, lineAbove: lineIndex > 0 ? lines[lineIndex - 1] : nil),
               lastLeftOpen.map({ leftOpen in leftOpen.place != opening.place || leftOpen.endLineIndex <= lineIndex }) ?? true {
                switch end(ofCommentIn: opening.place, openedOnLine: lineIndex, of: lines) {
                case .closed(let closingLineIndex, let offset):
                    let start = lineStart + opening.offset
                    while lineIndex < closingLineIndex {
                        lineStart += lines[lineIndex].utf16.count + 1
                        lineIndex += 1
                    }
                    ranges.append(NSRange(location: start, length: lineStart + offset - start))
                    // In a paragraph the rest of the closing line may open the next comment; after a block it is the block's.
                    if !opening.place.isBlock {
                        searchStart = offset
                        continue
                    }
                case .leftOpen(let endLineIndex):
                    lastLeftOpen = (opening.place, endLineIndex)
                }
            }
            lineStart += lines[lineIndex].utf16.count + 1
            lineIndex += 1
            searchStart = 0
        }
        return ranges
    }

    /// Whether some line of `markdown` has an opening marker and no closing one after it: a note without one, comments on one
    /// line among them, is not walked line by line.
    private static func leavesCommentOpenOnALine(_ markdown: String) -> Bool {
        var text = markdown
        return text.withUTF8 { bytes in
            var isOpen = false
            for index in bytes.indices {
                switch bytes[index] {
                case UInt8(ascii: "<"): isOpen = isOpen || starts("<!--", at: index, of: bytes)
                case UInt8(ascii: "-"): isOpen = isOpen && !starts("-->", at: index, of: bytes)
                case UInt8(ascii: "\n"): if isOpen { return true }
                default: continue
                }
            }
            return false
        }
    }

    private static func starts(_ marker: StaticString, at index: Int, of bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard index + marker.utf8CodeUnitCount <= bytes.count else { return false }
        return marker.withUTF8Buffer { markerBytes in markerBytes.indices.allSatisfy { offset in bytes[index + offset] == markerBytes[offset] } }
    }

    /// The text a comment is written in, which says where it may close.
    private struct Place: Equatable {
        /// How many quote markers its line starts with.
        let quoteDepth: Int
        /// Where the text of the list item starts that holds it, counted in its quote; 0 outside lists.
        let containerColumn: Int
        /// Whether it starts its line, or its list item's text, and so is a block of its own.
        let isBlock: Bool
    }

    /// Where `line` opens a comment that it does not close.
    private static func openingLeftOpen(in line: String, from firstOffset: Int, lineStart: Int, hiddenRanges: SortedRangeSet, containerColumn: Int,
                                        lineAbove: String?) -> (offset: Int, place: Place)? {
        guard ASCIIMarkerSearch.contains("<!--", inLine: line) else { return nil }
        let source = line as NSString
        let codeSpans = SortedRangeSet(MarkdownCodeRanges.codeSpans(in: source, range: NSRange(location: 0, length: source.length)).map(\.range))
        var searchStart = firstOffset
        while searchStart < source.length {
            let opening = source.range(of: "<!--", options: .literal, range: NSRange(location: searchStart, length: source.length - searchStart))
            guard opening.location != NSNotFound else { return nil }
            searchStart = NSMaxRange(opening)
            guard !codeSpans.intersects(opening), !MarkdownLinkSyntax.isEscaped(opening.location, in: source),
                  !hiddenRanges.intersects(NSRange(location: lineStart + opening.location, length: opening.length)) else { continue }
            guard let place = place(ofCommentAfter: source.substring(to: opening.location), containerColumn: containerColumn,
                                    lineAbove: lineAbove) else { return nil }
            // `<!-->` and `<!--->` are whole comments.
            let closingSearchStart = opening.location + 2
            let closing = source.range(of: "-->", options: .literal,
                                       range: NSRange(location: closingSearchStart, length: source.length - closingSearchStart))
            guard closing.location != NSNotFound else { return (opening.location, place) }
            // The rest of the line belongs to the block closed on it.
            if place.isBlock { return nil }
            searchStart = NSMaxRange(closing)
        }
        return nil
    }

    /// The text that holds a comment opened after `textBefore` on its line; nil where none can run over lines: in a heading, a
    /// table's row and code made by indentation.
    private static func place(ofCommentAfter textBefore: String, containerColumn: Int, lineAbove: String?) -> Place? {
        let (quoteDepth, content) = MarkdownQuoteSyntax.markersRemoved(from: Substring(textBefore))
        let place = { (isBlock: Bool) in Place(quoteDepth: quoteDepth, containerColumn: containerColumn, isBlock: isBlock) }
        let text = content.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            let indentation = MarkdownQuoteSyntax.indentation(of: textBefore, afterMarkers: quoteDepth)
            if indentation <= containerColumn + MarkdownFenceSyntax.maximumIndentation { return place(true) }
            // Indented further, it goes on with the paragraph above, or it is code.
            let above = lineAbove.map { line in MarkdownQuoteSyntax.markersRemoved(from: line, maximumDepth: quoteDepth).content } ?? ""
            return continuesParagraph(above) || MarkdownListSyntax.isListItem(above) ? place(false) : nil
        }
        // Nothing but a list item's marker. The item's text after five or more spaces is code.
        if !text.contains(where: \.isWhitespace), ListItemContainers.LineStart(of: content).listItemContentColumn != nil {
            let spaceCount = content.reversed().prefix(while: \.isWhitespace).count
            return spaceCount <= MarkdownFenceSyntax.maximumIndentation + 1 ? place(true) : nil
        }
        return text.hasPrefix("|") || MarkdownHeadingSyntax.level(of: String(content)) != nil ? nil : place(false)
    }

    private enum End {
        /// The line that closes the comment, and where on it the comment ends.
        case closed(lineIndex: Int, offset: Int)
        /// No line closes it before this one, which ends the text the comment is in.
        case leftOpen(endLineIndex: Int)
    }

    private static func end(ofCommentIn place: Place, openedOnLine openingLineIndex: Int, of lines: [String]) -> End {
        for lineIndex in lines.indices.dropFirst(openingLineIndex + 1) {
            let line = lines[lineIndex]
            let (quoteDepth, content) = MarkdownQuoteSyntax.markersRemoved(from: line, maximumDepth: place.quoteDepth)
            guard quoteDepth == place.quoteDepth else { return .leftOpen(endLineIndex: lineIndex) }
            let isInText = if place.isBlock {
                place.containerColumn == 0 || content.allSatisfy(\.isWhitespace)
                    || MarkdownQuoteSyntax.indentation(of: line, afterMarkers: quoteDepth) >= place.containerColumn
            } else {
                continuesParagraph(content)
            }
            guard isInText else { return .leftOpen(endLineIndex: lineIndex) }
            guard ASCIIMarkerSearch.contains("-->", inLine: line) else { continue }
            return .closed(lineIndex: lineIndex, offset: NSMaxRange((line as NSString).range(of: "-->", options: .literal)))
        }
        return .leftOpen(endLineIndex: lines.count)
    }

    /// Whether the line at `lineIndex` goes on with the paragraph of the list item above it without being indented as the item's text is, as
    /// CommonMark lets it: the item holds the lines after it too.
    private static func goesOnWithListItem(lineAt lineIndex: Int, of lines: [String], in fenceTracker: CodeFenceTracker) -> Bool {
        guard fenceTracker.containerColumn > 0, !fenceTracker.isInsideFence, lineIndex > 0 else { return false }
        let line = lines[lineIndex]
        guard MarkdownQuoteSyntax.indentation(of: line, afterMarkers: .max) < fenceTracker.containerColumn else { return false }
        // HTML that starts a line, a comment for one, is no part of a paragraph.
        let continuesText = { (text: String) in continuesParagraph(text) && !text.trimmingCharacters(in: .whitespaces).hasPrefix("<") }
        let (quoteDepth, content) = MarkdownQuoteSyntax.markersRemoved(from: line)
        guard continuesText(content) else { return false }
        let above = MarkdownQuoteSyntax.markersRemoved(from: lines[lineIndex - 1])
        guard above.depth == quoteDepth else { return false }
        let textAbove = above.content.trimmingCharacters(in: .whitespaces)
        let paragraphAbove = MarkdownListSyntax.isListItem(textAbove) ? String(textAbove.drop { character in !character.isWhitespace }) : textAbove
        return continuesText(paragraphAbove)
    }

    /// Whether `line`, its quote markers taken off, goes on with the paragraph above it, whatever its indentation.
    private static func continuesParagraph(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmedLine.isEmpty && !trimmedLine.hasPrefix(">") && !trimmedLine.hasPrefix("|") && !trimmedLine.hasPrefix("$$")
            && MarkdownHeadingSyntax.level(of: trimmedLine) == nil && MarkdownHeadingSyntax.setextUnderlineLevel(trimmedLine) == nil
            && MarkdownFenceSyntax.opening(trimmedLine) == nil && !MarkdownListSyntax.isThematicBreak(trimmedLine)
            && !MarkdownListSyntax.isListItem(trimmedLine)
    }
}
