/**
 * File: NotePreviewDocument.swift
 * -------------------------------
 * Layer: Core
 * Description: Splits a note into the blocks of its reading view, and finds headings by the text a link names.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.25
 * Date: 24/12/2026
 */

import Foundation
import Markdown

/// Whether a callout starts folded (`[!note]-`), unfolded (`[!note]+`), or cannot fold.
public enum CalloutFolding: Equatable, Sendable {
    case notFoldable, expanded, collapsed
}

/// One unit of a note's reading view. Headings are their own blocks so a link to a
/// heading can scroll to it; widgets (embeds, bases) sit between Markdown runs.
public indirect enum NotePreviewBlock: Equatable, Sendable {
    case markdown(String)
    case heading(level: Int, text: String, anchor: String)
    case callout(type: String, title: String, folding: CalloutFolding, body: [NotePreviewBlock])
    /// A line that is only an embed, such as `![[Lecture.pdf#page=3]]` or `![[video.mp4]]`.
    case embed(EmbedReference)
    /// The YAML of a ```` ```base ```` code block.
    case baseDefinition(String)
    /// A `$$…$$` block on lines of its own, source included; centered like Obsidian's.
    case displayMath(String)
    /// A fenced code block in a language a community plugin draws (`registerMarkdownCodeBlockProcessor`),
    /// such as ```` ```dataview ````: the language as the plugin registered it, and the
    /// code between the fences.
    case pluginCodeBlock(language: String, source: String)
    /// The text of a ```` ```mermaid ```` code block, which the reading view draws as a diagram.
    case mermaidDiagram(String)
    /// An `<iframe>` on lines of its own, or alone in a list item, whose page the reading view shows (`WebFrameSyntax`).
    case webFrame(WebFrameEmbed)
    /// A line of two or more pictures and nothing else, drawn as a grid on the phone (`PictureRows`).
    case pictureRow([EmbedReference])
}

public enum NotePreviewDocument {
    /// Callouts nested deeper than this stay quoted Markdown. Each level is split by a
    /// recursive call that walks the rest of the callout again, so without a limit a
    /// crafted note of thousands of levels would exhaust the stack of the thread building
    /// the reading view and take time that grows with the square of its size.
    static let maximumCalloutNestingDepth = 16

    /// A reading-view block with where its text is in the body it was split from.
    public struct LocatedBlock: Equatable, Sendable {
        public let block: NotePreviewBlock
        /// The UTF-16 offset in the body at which the block's first line starts, which
        /// keeps a note's place when it switches between reading and writing.
        public let startOffset: Int
        /// For a Markdown run, the UTF-16 offset in the body at which each of its lines
        /// starts, so a task on one of them can be found in the note. Empty for other blocks.
        public let lineStartOffsets: [Int]
        /// The blocks of a callout's body, located likewise. Empty for other blocks.
        public let body: [LocatedBlock]
        /// How many lines of the body the block spans, fences included: set for a plugin's code block and a web
        /// frame, 1 for other blocks, which do not need it.
        public var lineCount = 1
    }

    /// Splits a note body (frontmatter already removed) into reading-view blocks.
    /// Obsidian `%%` comments, and HTML comments over several lines, are removed first, so a comment
    /// around a heading, embed or formula hides all of it, as in Obsidian.
    public static func blocks(from body: String) -> [NotePreviewBlock] {
        locatedBlocks(from: body).map(\.block)
    }

    /// The `calloutContainerColumn` for a callout cut out of its note, as Live Preview holds
    /// one: a callout in a list item starts indented with the item's text, and read alone
    /// that indentation would make it code.
    public static func calloutContainerColumn(ofCutOutBlock markdown: String) -> Int {
        max(0, ListItemContainers.leadingColumns(of: markdown.prefix { character in character != "\n" }) - 3)
    }

    /// The blocks of `blocks(from:)`, each with where its lines start in `body`.
    /// - Parameter pluginCodeBlockLanguages: Languages community plugins draw; a fenced
    ///   block in one of them becomes a block of its own instead of staying code.
    /// - Parameter calloutContainerColumn: Where a callout may start when `body` is a callout
    ///   cut out of a list item: the column past which its first line is indented, less three.
    public static func locatedBlocks(from body: String, pluginCodeBlockLanguages: Set<String> = [], calloutContainerColumn: Int = 0) -> [LocatedBlock] {
        let commentRanges = ObsidianComments.rangesHidingBlocks(in: body)
        let bodyOffsets = ReplacedTextOffsets(replacements: commentRanges.map { commentRange in (commentRange, 0) })
        var lines: [String] = []
        var lineStartOffsets: [Int] = []
        var lineStart = 0
        for line in ObsidianComments.removing(commentRanges, from: body).components(separatedBy: "\n") {
            // Only removals were made, so every remaining character has a place in the body.
            lineStartOffsets.append(bodyOffsets.originalOffset(of: lineStart) ?? lineStart)
            lineStart += line.utf16.count + 1
            lines.append(line.hasSuffix("\r") ? String(line.dropLast()) : line)
        }
        return blocks(fromLines: lines, lineStartOffsets: lineStartOffsets, calloutDepth: 0, pluginCodeBlockLanguages: pluginCodeBlockLanguages,
                      calloutContainerColumn: calloutContainerColumn)
    }

    private static func blocks(fromLines lines: [String], lineStartOffsets: [Int], calloutDepth: Int, pluginCodeBlockLanguages: Set<String>,
                               calloutContainerColumn: Int = 0) -> [LocatedBlock] {
        let mathLines = DisplayMathLines(lines)
        var blocks: [LocatedBlock] = []
        var pendingMarkdown: [String] = []
        var pendingLineStartOffsets: [Int] = []
        /// Where the text of the list item starts that holds the pending run's first written line; nil until that line is read.
        var pendingContainerColumn: Int?
        func append(_ block: NotePreviewBlock, startingAtLine lineIndex: Int) {
            blocks.append(LocatedBlock(block: block, startOffset: lineStartOffsets[lineIndex], lineStartOffsets: [], body: []))
        }
        func appendMarkdown(_ lineIndices: ClosedRange<Int>) {
            pendingMarkdown.append(contentsOf: lines[lineIndices])
            pendingLineStartOffsets.append(contentsOf: lineStartOffsets[lineIndices])
        }
        func flushMarkdown() {
            if let containerColumn = pendingContainerColumn, containerColumn > 0 {
                removeItemIndentation(from: &pendingMarkdown, lineStartOffsets: &pendingLineStartOffsets, containerColumn: containerColumn)
            }
            pendingContainerColumn = nil
            for lineRange in runsEndedByTables(in: &pendingMarkdown, lineStartOffsets: &pendingLineStartOffsets) {
                let markdown = pendingMarkdown[lineRange].joined(separator: "\n")
                guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let runLineStartOffsets = Array(pendingLineStartOffsets[lineRange])
                blocks.append(LocatedBlock(block: .markdown(markdown), startOffset: runLineStartOffsets.first ?? 0,
                                           lineStartOffsets: runLineStartOffsets, body: []))
            }
            pendingMarkdown.removeAll()
            pendingLineStartOffsets.removeAll()
        }
        var listItems = ListItemContainers()
        var lineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex]
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if pendingContainerColumn == nil, !trimmedLine.isEmpty {
                var containersOfLine = listItems
                pendingContainerColumn = containersOfLine.containerColumn(of: ListItemContainers.LineStart(of: line))
            }
            // Fenced code passes through untouched; a base fence becomes a base view, a mermaid
            // fence a diagram unless a community plugin draws `mermaid`.
            if let (fence, info, containerColumn) = listItems.fenceOpening(of: line) {
                let language = info.lowercased()
                var closingIndex = lineIndex + 1
                while closingIndex < lines.count,
                      !MarkdownFenceSyntax.closes(fence, untrimmedLine: lines[closingIndex], containerColumn: containerColumn) {
                    closingIndex += 1
                }
                let lastFenceLineIndex = min(closingIndex, lines.count - 1)
                let code = lines[lineIndex...lastFenceLineIndex].dropFirst().dropLast(closingIndex < lines.count ? 1 : 0).joined(separator: "\n")
                // Matched as written, as Obsidian matches a processor's language.
                let pluginLanguage = MarkdownFenceSyntax.language(ofInfo: info)
                if language == "base" {
                    flushMarkdown()
                    append(.baseDefinition(code), startingAtLine: lineIndex)
                } else if !pluginLanguage.isEmpty, pluginCodeBlockLanguages.contains(pluginLanguage) {
                    flushMarkdown()
                    blocks.append(LocatedBlock(block: .pluginCodeBlock(language: pluginLanguage, source: code), startOffset: lineStartOffsets[lineIndex],
                                               lineStartOffsets: [], body: [], lineCount: lastFenceLineIndex - lineIndex + 1))
                } else if language == "mermaid" {
                    flushMarkdown()
                    append(.mermaidDiagram(code), startingAtLine: lineIndex)
                } else {
                    appendMarkdown(lineIndex...lastFenceLineIndex)
                }
                lineIndex = closingIndex + 1
                continue
            }
            // Display math is a block of its own, so `#` or `>` inside it means nothing.
            if trimmedLine.hasPrefix("$$") {
                let opening = mathLines.opening(at: lineIndex)
                if let opening, opening.isAtLineStart {
                    flushMarkdown()
                    append(.displayMath(lines[lineIndex...opening.lastLineIndex].joined(separator: "\n")), startingAtLine: lineIndex)
                    lineIndex = opening.lastLineIndex + 1
                    continue
                }
                // A closed `$$…$$` alone on its line is display math too. With text after
                // it (`$$E=mc^2$$ is famous`) it is inline math in a paragraph.
                if opening == nil, trimmedLine.hasSuffix("$$") {
                    flushMarkdown()
                    // In a list item the line starts with the item's indentation, which would make the formula code.
                    append(.displayMath(listItems.innermostContentColumn > 0 ? trimmedLine : line), startingAtLine: lineIndex)
                    lineIndex += 1
                    continue
                }
            }
            // A web page's frame is HTML, never a heading's text, and may run over several lines.
            if let found = WebFrameSyntax.frame(startingAt: lineIndex, lineCount: lines.count, line: { index in lines[index] }) {
                flushMarkdown()
                blocks.append(LocatedBlock(block: .webFrame(found.frame), startOffset: lineStartOffsets[lineIndex], lineStartOffsets: [], body: [],
                                           lineCount: found.lastLineIndex - lineIndex + 1))
                lineIndex = found.lastLineIndex + 1
                continue
            }
            if let heading = MarkdownHeadingSyntax.titledHeading(in: line) {
                flushMarkdown()
                append(.heading(level: heading.level, text: heading.text, anchor: anchor(forHeading: heading.text)), startingAtLine: lineIndex)
                lineIndex += 1
                continue
            }
            // A setext heading is its text line and its underline, which the block swallows.
            if let setextLevel = MarkdownHeadingSyntax.setextHeadingLevel(ofLine: line, nextLine: lineIndex + 1 < lines.count ? lines[lineIndex + 1] : nil) {
                flushMarkdown()
                let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
                append(.heading(level: setextLevel, text: text, anchor: anchor(forHeading: text)), startingAtLine: lineIndex)
                lineIndex += 2
                continue
            }
            // A callout may sit in a list item, where its quote markers are indented with the item's text.
            let containerColumn = max(listItems.innermostContentColumn, calloutContainerColumn)
            if calloutDepth < maximumCalloutNestingDepth, let callout = MarkdownQuoteSyntax.calloutHeader(in: line, containerColumn: containerColumn) {
                flushMarkdown()
                var bodyLines: [String] = []
                var bodyLineStartOffsets: [Int] = []
                let calloutBody = MarkdownQuoteSyntax.calloutBody(afterHeaderAt: lineIndex, lineCount: lines.count,
                    containerColumn: containerColumn) { index in lines[index] }
                for (bodyIndex, bodyLine) in calloutBody.enumerated() {
                    bodyLines.append(bodyLine.content)
                    bodyLineStartOffsets.append(lineStartOffsets[lineIndex + 1 + bodyIndex] + bodyLine.markerLength)
                }
                let body = Self.blocks(fromLines: bodyLines, lineStartOffsets: bodyLineStartOffsets, calloutDepth: calloutDepth + 1,
                                       pluginCodeBlockLanguages: pluginCodeBlockLanguages)
                let title = CalloutIconTitle.shownTitle(callout.title, metadata: callout.metadata, folding: callout.folding, bodyLines: bodyLines)
                blocks.append(LocatedBlock(block: .callout(type: callout.type, title: title, folding: callout.folding, body: body.map(\.block)),
                                           startOffset: lineStartOffsets[lineIndex], lineStartOffsets: [], body: body))
                lineIndex += 1 + calloutBody.count
                continue
            }
            // A web image (`![](https://…)`) is not a vault file, a YouTube video is a card (`isBlockOfItsOwn`). The image stays Markdown, which the
            // renderer draws from the web as it does an inline one. PDFs on a paragraph line among
            // pictures or text are each their viewer, the rest of the line Markdown (HUNT-351).
            let lineStart = lineStartOffsets[lineIndex]
            let standaloneEmbed = EmbedLocator.standaloneEmbed(onLine: line).flatMap { embed in embed.isBlockOfItsOwn ? embed : nil }
            if let embedBlocks = standaloneEmbed.map({ embed in [LocatedBlock(block: .embed(embed), startOffset: lineStart, lineStartOffsets: [], body: [])] })
                ?? ReadingPDFLine.locatedBlocks(of: line, lineStart: lineStart) {
                flushMarkdown()
                blocks.append(contentsOf: embedBlocks)
                lineIndex += 1
                continue
            }
            // A formula opened after other text (`- $$` in a list item, `Energy is $$`)
            // stays in its paragraph, closing line included, so that line does not start
            // a formula of its own.
            if let opening = mathLines.opening(at: lineIndex), let closingLineIndex = opening.closingLineIndex {
                appendMarkdown(lineIndex...closingLineIndex)
                lineIndex = closingLineIndex + 1
                continue
            }
            appendMarkdown(lineIndex...lineIndex)
            lineIndex += 1
        }
        flushMarkdown()
        return blocks
    }

    /// Takes the indentation of a list item's text off a run that starts inside the item, after a picture, a formula or a
    /// callout cut out of it: the run is drawn on its own, where four columns of indentation make the text code. A line
    /// indented less leaves the item, and the lines after it lose no more than it did. Code in the item stays code.
    static func removeItemIndentation(from lines: inout [String], lineStartOffsets: inout [Int], containerColumn: Int) {
        var removedColumns: Int?
        for lineIndex in lines.indices {
            let line = lines[lineIndex]
            guard line.contains(where: { character in !character.isWhitespace }) else { continue }
            let indentation = ListItemContainers.leadingColumns(of: line)
            if removedColumns == nil {
                guard indentation > MarkdownFenceSyntax.maximumIndentation,
                      indentation - containerColumn <= MarkdownFenceSyntax.maximumIndentation else { return }
            }
            let columns = min(removedColumns ?? indentation, indentation)
            guard columns > 0 else { return }
            removedColumns = columns
            var column = 0
            var removedLength = 0
            for byte in line.utf8 {
                guard column < columns else { break }
                column += byte == UInt8(ascii: "\t") ? 4 - column % 4 : 1
                removedLength += 1
            }
            lines[lineIndex] = String(decoding: line.utf8.dropFirst(removedLength), as: UTF8.self)
            lineStartOffsets[lineIndex] += removedLength
        }
    }

    /// The lines of a Markdown run, cut after each table that has text right under it. Obsidian and Live Preview end a table
    /// at a line that is no row of it, while the renderer's parser would take that line as one more row.
    /// In a list item a cut would take the text out of the item: an empty line is put under the table instead.
    private static func runsEndedByTables(in lines: inout [String], lineStartOffsets: inout [Int]) -> [Range<Int>] {
        guard lines.contains(where: MarkdownTableSyntax.isDelimiterRow) else { return [lines.indices] }
        var runs: [Range<Int>] = []
        var runStart = 0
        var insertedLineCount = 0
        for piece in CalloutTables.pieces(ofRunLines: lines) where piece.isTable {
            let tableStart = piece.lineRange.lowerBound + insertedLineCount
            let tableEnd = piece.lineRange.upperBound + insertedLineCount
            guard tableEnd < lines.count, NoteBlocks.continuesTextLazily(lines[tableEnd]) else { continue }
            let isInListItem = piece.indentationLength > 0 || MarkdownListSyntax.isListItem(lines[tableStart])
            if isInListItem, lines[tableEnd].first?.isWhitespace == true {
                lines.insert("", at: tableEnd)
                // The place of the line break before the text, which no other line of the run has.
                lineStartOffsets.insert(lineStartOffsets[tableEnd] - 1, at: tableEnd)
                insertedLineCount += 1
            } else if piece.indentationLength == 0 {
                runs.append(runStart..<tableEnd)
                runStart = tableEnd
            }
        }
        return runs + [runStart..<lines.count]
    }

    /// Obsidian matches heading links by heading text; the anchor normalizes spacing and
    /// case so `[[#Some  Heading]]` and `## some heading` meet.
    /// The characters a link cannot hold (`LinkCompletion.linkFragment(forHeading:)`) count as
    /// spaces, so a link written without them meets its heading.
    public static func anchor(forHeading text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let forbiddenHeadingLinkCharacters = NotePreviewDocumentPattern.forbiddenHeadingLinkCharacters.compiled()

    /// What Obsidian compares when a link names a heading: the anchor with the characters
    /// that a heading link cannot hold (`: # | ^ [ ]` and the other punctuation of
    /// Obsidian's `stripHeadingForLink`) turned into spaces and the spaces collapsed, so `[[Note#Step 1 Setup]]`
    /// finds `## Step 1: Setup`. An anchor of nothing but such characters is its own key.
    /// A colour's `~={#hex}` goes whole: `[[#Write by hand]]` finds `## ~={#D9730D}Write by hand=~`.
    public static func headingLinkKey(forAnchor anchor: String) -> String {
        let text = TextColorMarkup.openingMarkersAsSpaces(in: anchor)
        let stripped = forbiddenHeadingLinkCharacters.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        let key = stripped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return key.isEmpty ? anchor : key
    }

    /// Larger notes are shown as a link instead of being embedded in another note.
    public static let maximumEmbeddedNoteBytes = 1_048_576

    /// The part of a note from a heading up to the next heading of the same or higher
    /// level, as `![[Note#Heading]]` embeds it, with the UTF-16 offset in `body` at which it
    /// starts; nil when the note has no such heading. The anchor may be Obsidian's heading
    /// path, `parent#child`, which names the first `child` heading inside the `parent` section.
    public static func locatedSectionIfPresent(of body: String, headingAnchor: String) -> (text: String, location: Int)? {
        let lines = body.components(separatedBy: "\n")
        let headings = headingLines(in: lines, of: body)
        guard let targetPosition = headingPosition(matching: headingAnchor, in: headings) else { return nil }
        let target = headings[targetPosition]
        let endLineIndex = headings[(targetPosition + 1)...].first { heading in heading.level <= target.level }?.lineIndex ?? lines.count
        let location = lines[..<target.lineIndex].reduce(0) { length, line in length + line.utf16.count + 1 }
        return (lines[target.lineIndex..<endLineIndex].joined(separator: "\n"), location)
    }

    /// Headings of a note body in order, for the outline. Headings in code or in comments (`%%`, or
    /// `<!-- -->` over several lines) are not headings, and neither is a formula's line above a `=`.
    public static func outline(of body: String) -> [(level: Int, text: String, anchor: String)] {
        headingLines(in: body.components(separatedBy: "\n"), of: body).map { heading in (heading.level, heading.text, heading.anchor) }
    }

    /// Where the line of the `occurrence`th heading (from zero) with `anchor` starts in `body`
    /// (frontmatter already removed), counting headings as the outline lists them. An anchor
    /// no heading has may be a heading's GitHub slug, as tables of contents link, or Obsidian's
    /// heading path, `parent#child`.
    public static func headingLineLocation(ofHeadingWithAnchor anchor: String, occurrence: Int = 0, in body: String) -> Int? {
        let lines = body.components(separatedBy: "\n")
        let headings = headingLines(in: lines, of: body)
        var matchingHeadings = headings.filter { heading in heading.anchor == anchor }
        if matchingHeadings.isEmpty {
            // A link spells the heading without the characters a heading link cannot hold.
            let linkKey = headingLinkKey(forAnchor: anchor)
            matchingHeadings = headings.filter { heading in headingLinkKey(forAnchor: heading.anchor) == linkKey }
        }
        let target: HeadingLine
        if matchingHeadings.indices.contains(occurrence) {
            target = matchingHeadings[occurrence]
        } else if matchingHeadings.isEmpty, occurrence == 0,
                  let slugPosition = HeadingSlug.position(ofSlug: anchor, amongHeadingAnchors: headings.map(\.anchor)) {
            target = headings[slugPosition]
        } else if matchingHeadings.isEmpty, occurrence == 0,
                  let pathPosition = headingPosition(ofPath: anchor, among: headings.map { heading in (heading.level, heading.anchor) }) {
            target = headings[pathPosition]
        } else {
            return nil
        }
        return lines[..<target.lineIndex].reduce(0) { length, line in length + line.utf16.count + 1 }
    }

    /// The heading whose section holds the place `location` (UTF-16) of `body` (frontmatter already removed), a place in the
    /// heading's own line included: its anchor, and which of the headings with that anchor it is, from zero. Nil above the first heading.
    public static func heading(holding location: Int, in body: String) -> (anchor: String, occurrence: Int)? {
        let lines = body.components(separatedBy: "\n")
        var lineIndex = 0
        var nextLineStart = lines[0].utf16.count + 1
        while nextLineStart <= location, lineIndex + 1 < lines.count {
            lineIndex += 1
            nextLineStart += lines[lineIndex].utf16.count + 1
        }
        let headingsAbove = headingLines(in: lines, of: body).prefix { heading in heading.lineIndex <= lineIndex }
        return headingsAbove.last.map { heading in
            (heading.anchor, headingsAbove.dropLast().count { earlierHeading in earlierHeading.anchor == heading.anchor })
        }
    }

    private struct HeadingLine {
        let lineIndex: Int
        let level: Int
        let text: String
        let anchor: String
    }

    /// Every heading with its line, found in one pass that follows code fences and
    /// comments across lines, as the outline and sections both need.
    private static func headingLines(in lines: [String], of body: String) -> [HeadingLine] {
        let commentRanges = ObsidianComments.rangesHidingBlocks(in: body)
        var fenceTracker = CodeFenceTracker()
        var headings: [HeadingLine] = []
        var nextLineStart = 0
        var commentIndex = 0
        // Made at the first line that holds a `$$`; most notes have none, which is asked once of the whole text.
        let mayHoldFormulas = ASCIIMarkerSearch.contains("$$", inLine: body)
        lazy var mathLines = DisplayMathLines(lines)
        var lastFormulaLineIndex = -1
        for (lineIndex, line) in lines.enumerated() {
            var visibleLine = line
            // Offsets matter only while a comment lies ahead; most notes have none.
            if commentIndex < commentRanges.count {
                let lineRange = NSRange(location: nextLineStart, length: line.utf16.count)
                nextLineStart = NSMaxRange(lineRange) + 1
                while commentIndex < commentRanges.count, NSMaxRange(commentRanges[commentIndex]) <= lineRange.location { commentIndex += 1 }
                if commentIndex < commentRanges.count, commentRanges[commentIndex].location <= lineRange.location { continue }
                // `## Title %%note%%` is the heading "Title", as reading view shows it.
                let commentsOnLine = commentRanges[commentIndex...].prefix { commentRange in commentRange.location < NSMaxRange(lineRange) }
                if !commentsOnLine.isEmpty {
                    visibleLine = ObsidianComments.removing(commentsOnLine.map { commentRange in
                        let rangeOnLine = NSIntersectionRange(commentRange, lineRange)
                        return NSRange(location: rangeOnLine.location - lineRange.location, length: rangeOnLine.length)
                    }, from: line)
                }
            }
            let isInFormula = lineIndex <= lastFormulaLineIndex
            guard isInFormula || !fenceTracker.isCodeLine(untrimmedLine: line) else { continue }
            if mayHoldFormulas, !isInFormula, ASCIIMarkerSearch.contains("$$", inLine: line),
               let closingIndex = mathLines.closingLineIndex(ofBlockOpenedAt: lineIndex) { lastFormulaLineIndex = closingIndex }
            if let heading = MarkdownHeadingSyntax.titledHeading(in: visibleLine) {
                headings.append(HeadingLine(lineIndex: lineIndex, level: heading.level, text: heading.text, anchor: anchor(forHeading: heading.text)))
            } else if !isInFormula, let setextLevel = MarkdownHeadingSyntax.setextHeadingLevel(ofLine: visibleLine,
                                                                                 nextLine: lineIndex + 1 < lines.count ? lines[lineIndex + 1] : nil) {
                let text = visibleLine.trimmingCharacters(in: .whitespacesAndNewlines)
                headings.append(HeadingLine(lineIndex: lineIndex, level: setextLevel, text: text, anchor: anchor(forHeading: text)))
            }
        }
        return headings
    }

    private static func headingPosition(matching headingAnchor: String, in headings: [HeadingLine]) -> Int? {
        if let exactPosition = headings.firstIndex(where: { heading in heading.anchor == headingAnchor }) { return exactPosition }
        let linkKey = headingLinkKey(forAnchor: headingAnchor)
        if let keyPosition = headings.firstIndex(where: { heading in headingLinkKey(forAnchor: heading.anchor) == linkKey }) { return keyPosition }
        if let slugPosition = HeadingSlug.position(ofSlug: headingAnchor, amongHeadingAnchors: headings.map(\.anchor)) { return slugPosition }
        // A heading's own text may contain `#` (`C#`), so the path form is tried second.
        return headingPosition(ofPath: headingAnchor, among: headings.map { heading in (heading.level, heading.anchor) })
    }

    /// The heading Obsidian's heading path `parent#child` names: the first `child` inside the section of `parent`, for any number
    /// of parents. Nil for an anchor that is no path or that leads to no heading.
    public static func headingPosition(ofPath headingAnchor: String, among headings: [(level: Int, anchor: String)]) -> Int? {
        guard headingAnchor.contains("#") else { return nil }
        let pathAnchors = headingAnchor.components(separatedBy: "#").map(anchor(forHeading:)).filter { pathAnchor in !pathAnchor.isEmpty }
        guard pathAnchors.count > 1 else { return nil }
        var searchRange = headings.startIndex..<headings.endIndex
        var matchedPosition: Int?
        for pathAnchor in pathAnchors {
            let pathKey = headingLinkKey(forAnchor: pathAnchor)
            guard let position = headings[searchRange].firstIndex(where: { heading in
                heading.anchor == pathAnchor || headingLinkKey(forAnchor: heading.anchor) == pathKey
            }) else { return nil }
            matchedPosition = position
            let level = headings[position].level
            let sectionEnd = headings[(position + 1)..<searchRange.upperBound].firstIndex { heading in heading.level <= level } ?? searchRange.upperBound
            searchRange = (position + 1)..<sectionEnd
        }
        return matchedPosition
    }
}

extension NotePreviewDocument {
    /// A reference definition (`[label]: destination`), which links elsewhere in the run use.
    private static let referenceDefinitionPattern = NotePreviewDocumentPattern.referenceDefinitionPattern.compiled()

    /// The blocks with each run of Markdown divided into sections as Obsidian's reading view
    /// divides a note, one per top-level block (a paragraph, a list, a table, a quote, a code
    /// block), so community plugins' post-processors see and change one section at a time.
    /// Callout bodies are divided too. A run with reference definitions stays whole, since
    /// its links need them.
    public static func dividedIntoSections(_ blocks: [LocatedBlock]) -> [LocatedBlock] {
        blocks.flatMap { located -> [LocatedBlock] in
            switch located.block {
            case .markdown:
                return sections(of: located)
            case .callout(let type, let title, let folding, _):
                let body = dividedIntoSections(located.body)
                return [LocatedBlock(block: .callout(type: type, title: title, folding: folding, body: body.map(\.block)),
                                     startOffset: located.startOffset, lineStartOffsets: located.lineStartOffsets, body: body, lineCount: located.lineCount)]
            default:
                return [located]
            }
        }
    }

    private static func sections(of located: LocatedBlock) -> [LocatedBlock] {
        guard case .markdown(let markdown) = located.block else { return [located] }
        let lines = markdown.components(separatedBy: "\n")
        guard lines.count > 1, lines.count == located.lineStartOffsets.count,
              referenceDefinitionPattern.firstMatch(in: markdown, range: NSRange(location: 0, length: (markdown as NSString).length)) == nil else { return [located] }
        // A run nested too deeply to parse, or whose lines the parser counts otherwise, stays whole.
        guard let document = BoundedMarkdownParser.document(parsingLinesOf: markdown) else { return [located] }
        var sections: [LocatedBlock] = []
        for child in document.children {
            guard let range = child.range else { return [located] }
            let firstLineIndex = range.lowerBound.line - 1
            // The range ends just after the block; at the start of a line, that line is not the block's.
            let lastLineIndex = range.upperBound.column == 1 ? range.upperBound.line - 2 : range.upperBound.line - 1
            guard lines.indices.contains(firstLineIndex), lines.indices.contains(lastLineIndex), firstLineIndex <= lastLineIndex else { return [located] }
            if let previous = sections.last, let previousLast = previous.lineStartOffsets.last,
               let previousLastIndex = located.lineStartOffsets.firstIndex(of: previousLast), previousLastIndex >= firstLineIndex {
                return [located]
            }
            sections.append(LocatedBlock(block: .markdown(lines[firstLineIndex...lastLineIndex].joined(separator: "\n")),
                                         startOffset: located.lineStartOffsets[firstLineIndex],
                                         lineStartOffsets: Array(located.lineStartOffsets[firstLineIndex...lastLineIndex]), body: [],
                                         lineCount: lastLineIndex - firstLineIndex + 1))
        }
        return sections.isEmpty ? [located] : sections
    }
}

/// The constant patterns of `NotePreviewDocument`; `StaticPatternTests` compiles every case.
enum NotePreviewDocumentPattern: String, StaticPatternSet {
    case referenceDefinitionPattern = #"^ {0,3}\[[^\]]+\]:"#
    /// The characters Obsidian's `stripHeadingForLink` replaces with a space.
    case forbiddenHeadingLinkCharacters = ##"[!"#$%&()*+,.:;<=>?@^`{|}~/\[\]\\\r\n]"##

    var options: NSRegularExpression.Options { [.anchorsMatchLines] }
}
