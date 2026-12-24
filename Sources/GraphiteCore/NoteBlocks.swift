/**
 * File: NoteBlocks.swift
 * ----------------------
 * Layer: Core
 * Description: The blocks of a note a link to a block identifier can name, and what an embed of one shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 24/12/2026
 */

import Foundation

/// A block of a note that `[[Note#^id]]` can link to: a paragraph, a list item, or a
/// whole list, table, quote, callout, or code block.
public struct NoteBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `list` is a whole list, and `heading` a heading's own line: each has a block only when an `^id` names it.
        case paragraph, listItem, list, table, quote, code, math, heading
    }

    public let kind: Kind
    /// The block's text in the note, without an `^id` of its own.
    public let range: NSRange
    public let text: String
    /// The block's `^id`, if it has one.
    public let identifier: String?
    /// The range of the `^id` marker (with its leading space or its own line), if any.
    public let identifierRange: NSRange?
    /// What an embed of the block shows: the block, and for a list item the items nested
    /// under it. For a list item with an `^id` the text still holds the marker, which
    /// reading view does not draw.
    public let embeddedRange: NSRange
    public let embeddedText: String

    init(kind: Kind, range: NSRange, text: String, identifier: String?, identifierRange: NSRange?, embeddedRange: NSRange? = nil, embeddedText: String? = nil) {
        self.kind = kind
        self.range = range
        self.text = text
        self.identifier = identifier
        self.identifierRange = identifierRange
        self.embeddedRange = embeddedRange ?? range
        self.embeddedText = embeddedText ?? text
    }

    /// Lists, tables, quotes, callouts, code, and math take their `^id` on a line of their
    /// own after the block; other blocks take it at the end of their last line.
    public var takesIdentifierOnOwnLine: Bool { kind != .paragraph && kind != .listItem }
}

public enum NoteBlocks {
    /// Indentation that makes a line indented code outside a list.
    private static let indentedCodeColumns = 4

    /// The blocks of `text`, in order. Frontmatter, thematic breaks and headings without an `^id` are not blocks.
    public static func blocks(in text: String) -> [NoteBlock] {
        let source = text as NSString
        var lines: [(range: NSRange, content: String)] = []
        var location = FrontmatterLocator.length(in: source)
        while location < source.length {
            var lineEnd = 0, contentsEnd = 0
            source.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let contentRange = NSRange(location: location, length: contentsEnd - location)
            lines.append((contentRange, source.substring(with: contentRange)))
            location = lineEnd
        }
        func isBlank(_ lineIndex: Int) -> Bool { lines[lineIndex].content.trimmingCharacters(in: .whitespaces).isEmpty }
        var blocks: [NoteBlock] = []
        var lineIndex = 0
        // Indented lines after a list item belong to the item rather than being indented code.
        var isInsideList = false
        var listStartLineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex].content
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { lineIndex += 1; continue }
            let startsIndented = line.first == " " || line.first == "\t"
            if MarkdownBlockIdentifierSyntax.identifierOnOwnLine(trimmedLine) != nil { lineIndex += 1; continue }
            if !isInsideList && ListItemContainers.leadingColumns(of: line) >= indentedCodeColumns {
                // Indented code: a trailing `^word` in it is code, not an identifier.
                var endIndex = lineIndex
                var scanIndex = lineIndex + 1
                while scanIndex < lines.count, isBlank(scanIndex) || ListItemContainers.leadingColumns(of: lines[scanIndex].content) >= indentedCodeColumns {
                    if !isBlank(scanIndex) { endIndex = scanIndex }
                    scanIndex += 1
                }
                blocks.append(finishedBlock(.code, lines: lines, from: lineIndex, through: &endIndex, source: source))
                lineIndex = endIndex + 1
                continue
            }
            // A thematic break such as `***`, `---` or `- - -` is not a block either.
            let isHeading = MarkdownHeadingSyntax.level(of: line) != nil
            if isHeading || MarkdownListSyntax.isThematicBreak(line) {
                if !startsIndented { isInsideList = false }
                var headingEndIndex = lineIndex
                if isHeading, let heading = headingWithIdentifier(lines: lines, from: lineIndex, through: &headingEndIndex, source: source) {
                    blocks.append(heading)
                }
                lineIndex = headingEndIndex + 1
                continue
            }
            var endIndex = lineIndex
            let kind: NoteBlock.Kind
            if let (fence, _) = MarkdownFenceSyntax.opening(trimmedLine) {
                kind = .code
                // A fence indented further than one may be ends at one indented like it, not at the end of the note.
                let containerColumn = max(ListItemContainers.containerColumn(ofLineAt: lines[lineIndex].range.location, in: source),
                                          ListItemContainers.leadingColumns(of: line) - MarkdownFenceSyntax.maximumIndentation)
                endIndex += 1
                while endIndex < lines.count,
                      !MarkdownFenceSyntax.closes(fence, untrimmedLine: lines[endIndex].content, containerColumn: containerColumn) { endIndex += 1 }
                endIndex = min(endIndex, lines.count - 1)
            } else if opensDisplayMath(trimmedLine) {
                kind = .math
                let closesOnSameLine = trimmedLine.count > 2 && trimmedLine.hasSuffix("$$") && trimmedLine != "$$"
                if !closesOnSameLine {
                    endIndex += 1
                    while endIndex < lines.count, !DisplayMathLines.closesOpenBlock(lines[endIndex].content) { endIndex += 1 }
                    endIndex = min(endIndex, lines.count - 1)
                }
            } else if trimmedLine.hasPrefix(">") {
                kind = .quote
                // A text line right under quoted text continues it lazily, so the quote (and an
                // `^id` added after it) extends past that line.
                while endIndex + 1 < lines.count {
                    let next = lines[endIndex + 1].content
                    let continuesQuotedText = !lines[endIndex].content.drop { character in character == ">" || character == " " || character == "\t" }.isEmpty
                    guard next.trimmingCharacters(in: .whitespaces).hasPrefix(">") || continuesQuotedText && continuesTextLazily(next) else { break }
                    endIndex += 1
                }
            } else if trimmedLine.hasPrefix("|")
                        || (lineIndex + 1 < lines.count && MarkdownTableSyntax.startsTable(header: trimmedLine, delimiter: lines[lineIndex + 1].content)) {
                // A table without outer pipes is a table too, so a block identifier goes
                // after it rather than into its last cell.
                kind = .table
                let isTable = lineIndex + 1 < lines.count && MarkdownTableSyntax.startsTable(header: trimmedLine, delimiter: lines[lineIndex + 1].content)
                if isTable { endIndex += 1 }
                // Text right under a table is a block of its own, as in Obsidian and where the table is drawn (`CalloutTables`).
                // Lines with a pipe that are no table are a paragraph, which such text continues.
                let takesRowsWithoutLeadingPipe = !isTable || !trimmedLine.hasPrefix("|")
                while endIndex + 1 < lines.count {
                    let next = lines[endIndex + 1].content
                    let continuesBlock = takesRowsWithoutLeadingPipe && continuesTextLazily(next) && (!isTable || next.contains("|"))
                    guard next.trimmingCharacters(in: .whitespaces).hasPrefix("|") || continuesBlock else { break }
                    endIndex += 1
                }
            } else if MarkdownListSyntax.isListItem(line) {
                kind = .listItem
                if !isInsideList { listStartLineIndex = lineIndex }
                // Code the item opens on its first line (```` - ```js ````) is the item's, to its closing fence.
                if let (fence, _) = MarkdownFenceSyntax.openingAfterListMarker(line) {
                    let contentColumn = ListItemContainers.LineStart(of: line).listItemContentColumn ?? 0
                    endIndex += 1
                    while endIndex < lines.count,
                          !MarkdownFenceSyntax.closes(fence, untrimmedLine: lines[endIndex].content, containerColumn: contentColumn) {
                        endIndex += 1
                    }
                    endIndex = min(endIndex, lines.count - 1)
                }
                // Continuation lines indented under the item belong to it. A fenced code block
                // or display math under the item is a block of its own, so its content (which
                // can hold blank lines and `^word` text) never becomes part of the item's text.
                while endIndex + 1 < lines.count {
                    let next = lines[endIndex + 1].content
                    let trimmedNext = next.trimmingCharacters(in: .whitespaces)
                    guard !trimmedNext.isEmpty, next.first == " " || next.first == "\t", !MarkdownListSyntax.isListItem(next),
                          MarkdownFenceSyntax.opening(trimmedNext) == nil, !opensDisplayMath(trimmedNext) else { break }
                    endIndex += 1
                }
            } else {
                var isSetextHeading = false
                while endIndex + 1 < lines.count {
                    let next = lines[endIndex + 1].content
                    let trimmedNext = next.trimmingCharacters(in: .whitespaces)
                    // `Text` over `---` or `===` is a heading, which is not a block; adding an
                    // `^id` after the underline would turn it back into text.
                    if MarkdownHeadingSyntax.setextUnderlineLevel(next) != nil { isSetextHeading = true; endIndex += 1; break }
                    guard !trimmedNext.isEmpty, MarkdownHeadingSyntax.level(of: next) == nil, MarkdownFenceSyntax.opening(trimmedNext) == nil,
                          !MarkdownListSyntax.isThematicBreak(next), MarkdownListSyntax.listLine(next) == nil, !trimmedNext.hasPrefix("|"),
                          !opensDisplayMath(trimmedNext), MarkdownBlockIdentifierSyntax.identifierOnOwnLine(trimmedNext) == nil else { break }
                    endIndex += 1
                }
                if isSetextHeading {
                    if !startsIndented { isInsideList = false }
                    if let heading = headingWithIdentifier(lines: lines, from: lineIndex, through: &endIndex, source: source) { blocks.append(heading) }
                    lineIndex = endIndex + 1
                    continue
                }
                kind = .paragraph
            }
            if kind == .listItem { isInsideList = true } else if !startsIndented { isInsideList = false }
            let itemEndIndex = endIndex
            let isTextOfListItem = kind != .listItem && isInsideList
            var block = finishedBlock(kind, isTextOfListItem: isTextOfListItem, lines: lines, from: lineIndex, through: &endIndex, source: source)
            if kind == .listItem, block.identifier != nil {
                // An embed of the item shows its nested items too, as Obsidian embeds the item with its sub-list.
                let nestedEndIndex = endOfNestedLines(afterItemEndingAt: itemEndIndex, parentColumns: ListItemContainers.leadingColumns(of: line), in: lines)
                if nestedEndIndex > itemEndIndex {
                    let embeddedRange = NSRange(location: block.range.location, length: NSMaxRange(lines[nestedEndIndex].range) - block.range.location)
                    block = NoteBlock(kind: block.kind, range: block.range, text: block.text, identifier: block.identifier,
                        identifierRange: block.identifierRange,
                                      embeddedRange: embeddedRange, embeddedText: source.substring(with: embeddedRange))
                }
            }
            blocks.append(block)
            // Obsidian's documented form for a whole list: its `^id` on a line of its own,
            // after a blank line. The last item can end with text or a block of its own, and have an `^id` of its own.
            if kind == .listItem || isTextOfListItem,
               let identifierLineIndex = identifierLineAfterBlankLines(following: endIndex, in: lines),
               block.identifier == nil || ListItemContainers.leadingColumns(of: lines[identifierLineIndex].content) == 0 {
                let firstRange = lines[listStartLineIndex].range, lastRange = lines[itemEndIndex].range
                let listRange = NSRange(location: firstRange.location, length: NSMaxRange(lastRange) - firstRange.location)
                let listIdentifier = MarkdownBlockIdentifierSyntax.identifierOnOwnLine(lines[identifierLineIndex].content)
                blocks.append(NoteBlock(kind: .list, range: listRange, text: source.substring(with: listRange),
                                        identifier: listIdentifier, identifierRange: lines[identifierLineIndex].range))
                endIndex = identifierLineIndex
                isInsideList = false
            }
            lineIndex = endIndex + 1
        }
        return blocks
    }

    /// The last line of the items nested under a list item whose own lines end at `itemEndIndex`:
    /// the lines after it, up to the next that is not indented past the item (blank lines
    /// inside a loose list do not end it).
    private static func endOfNestedLines(afterItemEndingAt itemEndIndex: Int, parentColumns: Int, in lines: [(range: NSRange, content: String)]) -> Int {
        var lastNestedIndex = itemEndIndex
        var scanIndex = itemEndIndex + 1
        while scanIndex < lines.count {
            let content = lines[scanIndex].content
            if content.trimmingCharacters(in: .whitespaces).isEmpty { scanIndex += 1; continue }
            guard ListItemContainers.leadingColumns(of: content) > parentColumns else { break }
            lastNestedIndex = scanIndex
            scanIndex += 1
        }
        return lastNestedIndex
    }

    /// The block spanning the lines from `firstIndex` through `endIndex`, with its `^id`.
    /// `endIndex` moves past an `^id` line that belongs to the block.
    /// `isTextOfListItem` says that it stands indented in a list, which an `^id` that is not indented names as a whole.
    private static func finishedBlock(_ kind: NoteBlock.Kind, isTextOfListItem: Bool = false, lines: [(range: NSRange, content: String)],
                                      from firstIndex: Int, through endIndex: inout Int, source: NSString) -> NoteBlock {
        let firstRange = lines[firstIndex].range, lastRange = lines[endIndex].range
        var blockRange = NSRange(location: firstRange.location, length: NSMaxRange(lastRange) - firstRange.location)
        var identifier: String?
        var identifierRange: NSRange?
        let lastLine = lines[endIndex].content
        // A quote or callout takes it on the end of its last line as well.
        if kind == .paragraph || kind == .listItem || kind == .quote, let trailingIdentifier = MarkdownBlockIdentifierSyntax.trailingIdentifier(in: lastLine) {
            identifier = trailingIdentifier.identifier
            let markerRange = NSRange(location: lastRange.location + trailingIdentifier.markerRange.location, length: trailingIdentifier.markerRange.length)
            identifierRange = markerRange
            blockRange.length = markerRange.location - blockRange.location
        } else if endIndex + 1 < lines.count, let lineIdentifier = MarkdownBlockIdentifierSyntax.identifierOnOwnLine(lines[endIndex + 1].content) {
            identifier = lineIdentifier
            identifierRange = lines[endIndex + 1].range
            endIndex += 1
        } else if kind != .listItem, let identifierLineIndex = identifierLineAfterBlankLines(following: endIndex, in: lines),
                  !isTextOfListItem || ListItemContainers.leadingColumns(of: lines[identifierLineIndex].content) > 0 {
            // Obsidian's documented form for tables, quotes, and callouts: the `^id` on a
            // line of its own with a blank line before it. There it names a paragraph, a picture or a heading above it too.
            identifier = MarkdownBlockIdentifierSyntax.identifierOnOwnLine(lines[identifierLineIndex].content)
            identifierRange = lines[identifierLineIndex].range
            endIndex = identifierLineIndex
        }
        return NoteBlock(kind: kind, range: blockRange, text: source.substring(with: blockRange), identifier: identifier, identifierRange: identifierRange)
    }

    /// The heading of the lines from `firstIndex` through `endIndex`, when an `^id` on a line of its own names it.
    private static func headingWithIdentifier(lines: [(range: NSRange, content: String)], from firstIndex: Int, through endIndex: inout Int,
                                              source: NSString) -> NoteBlock? {
        let heading = finishedBlock(.heading, lines: lines, from: firstIndex, through: &endIndex, source: source)
        return heading.identifier == nil ? nil : heading
    }

    /// The index of an `^id` line that follows `lineIndex` after one or more blank lines.
    private static func identifierLineAfterBlankLines(following lineIndex: Int, in lines: [(range: NSRange, content: String)]) -> Int? {
        var candidateIndex = lineIndex + 1
        while candidateIndex < lines.count, lines[candidateIndex].content.trimmingCharacters(in: .whitespaces).isEmpty { candidateIndex += 1 }
        guard candidateIndex > lineIndex + 1, candidateIndex < lines.count,
              MarkdownBlockIdentifierSyntax.identifierOnOwnLine(lines[candidateIndex].content) != nil else { return nil }
        return candidateIndex
    }

    /// Whether `line` continues the text above it (a lazy continuation line) rather than
    /// ending the block with a blank line or starting a block of its own.
    static func continuesTextLazily(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        return !trimmedLine.isEmpty && !trimmedLine.hasPrefix(">") && !trimmedLine.hasPrefix("|")
            && MarkdownHeadingSyntax.level(of: line) == nil && MarkdownFenceSyntax.opening(trimmedLine) == nil
            && !MarkdownListSyntax.isThematicBreak(line) && MarkdownListSyntax.listLine(line) == nil
            && !opensDisplayMath(trimmedLine) && MarkdownBlockIdentifierSyntax.identifierOnOwnLine(trimmedLine) == nil
    }

    /// Whether a line starting with `$$` opens display math. `$$a$$ and text` is inline
    /// math at the start of a paragraph; its `$$` pair closes on the same line.
    private static func opensDisplayMath(_ trimmedLine: String) -> Bool {
        guard trimmedLine.hasPrefix("$$") else { return false }
        let afterOpening = trimmedLine.dropFirst(2)
        guard let closing = afterOpening.range(of: "$$") else { return true }
        return closing.upperBound == afterOpening.endIndex
    }

    /// The block with this `^id`, compared without case as Obsidian does.
    public static func block(withIdentifier identifier: String, in text: String) -> NoteBlock? {
        blocks(in: text).first { block in block.identifier?.caseInsensitiveCompare(identifier) == .orderedSame }
    }

    /// The part of a note an embed's subpath names: a block (`^id`), a heading's section,
    /// or the whole body when there is no subpath. Nil when the subpath names no block or
    /// heading of the note, which Obsidian reports instead of showing the whole note.
    public static func embeddedPart(of body: String, subpath: String?) -> String? {
        locatedEmbeddedPart(of: body, subpath: subpath)?.text
    }

    /// `embeddedPart` with the UTF-16 offset in `body` at which the part starts, so a task
    /// of an embedded note can be found in that note.
    public static func locatedEmbeddedPart(of body: String, subpath: String?) -> (text: String, location: Int)? {
        guard let subpath, !subpath.isEmpty else { return (body, 0) }
        if subpath.hasPrefix("^") {
            return block(withIdentifier: String(subpath.dropFirst()), in: body).map { block in (block.embeddedText, block.embeddedRange.location) }
        }
        return NotePreviewDocument.locatedSectionIfPresent(of: body, headingAnchor: NotePreviewDocument.anchor(forHeading: subpath))
    }

    /// What reading view and Live Preview show for an embed whose subpath names nothing,
    /// in Obsidian's words.
    public static func missingSectionMessage(subpath: String, noteName: String) -> String {
        "Unable to find section #\(subpath) in \(noteName)"
    }

    /// A new identifier in Obsidian's style: six random lowercase letters and digits,
    /// not used by another block of the note.
    public static func newIdentifier(avoiding existing: Set<String>) -> String {
        let characters = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        while true {
            let identifier = String((0..<6).map { _ in characters.randomElement() ?? "a" })
            if !existing.contains(identifier) { return identifier }
        }
    }

    /// The edit that gives `block`, a block of `text`, the identifier `identifier`.
    public static func addingIdentifier(_ identifier: String, to block: NoteBlock, in text: String) -> MarkdownTextEdit {
        let source = text as NSString
        let location = min(NSMaxRange(block.range), source.length)
        let insertion: String
        if !block.takesIdentifierOnOwnLine {
            insertion = " ^" + identifier
        } else {
            let lineEnding = lineEnding(at: location, in: source)
            // The marker line keeps the block's indentation, so a block inside a list item stays in it.
            let blockStart = min(block.range.location, source.length)
            let firstLine = source.substring(with: source.lineRange(for: NSRange(location: blockStart, length: 0)))
            let indentation = String(firstLine.prefix { character in character == " " || character == "\t" })
            switch block.kind {
            case .code, .math:
                // A fence or `$$` closes the block, so the marker can follow directly. Code marked by its indentation alone
                // ends only at a line indented less. It never stands in a list item, so the marker takes no indentation: any
                // could make it a line of the code, whose first line can be the deepest.
                let isIndentedCode = block.kind == .code && ListItemContainers.leadingColumns(of: firstLine) >= indentedCodeColumns
                    && ListItemContainers.containerColumn(ofLineAt: blockStart, in: source) == 0
                let markerIndentation = isIndentedCode ? "" : indentation
                insertion = lineEnding + markerIndentation + "^" + identifier
            default:
                // Obsidian's form, with a blank line before and after: a line right under a
                // table becomes a row, and one under a quote continues the quote.
                let nextLineStart = NSMaxRange(source.lineRange(for: NSRange(location: location, length: 0)))
                let nextLineIsBlank = nextLineStart >= source.length
                    || source.substring(with: source.lineRange(for: NSRange(location: nextLineStart, length: 0))).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                insertion = lineEnding + lineEnding + indentation + "^" + identifier + (nextLineIsBlank ? "" : lineEnding)
            }
        }
        return MarkdownTextEdit(range: NSRange(location: location, length: 0), replacement: insertion,
                                selectionAfter: NSRange(location: location + insertion.utf16.count, length: 0))
    }

    /// The line ending after `location`, or the note's first one at its end, so a new line
    /// keeps a CR LF note's line endings.
    private static func lineEnding(at location: Int, in source: NSString) -> String {
        if location < source.length {
            if source.character(at: location) == 0x0D, location + 1 < source.length, source.character(at: location + 1) == 0x0A { return "\r\n" }
            if source.character(at: location) == 0x0A { return "\n" }
        }
        let firstLineFeed = source.range(of: "\n")
        guard firstLineFeed.location != NSNotFound, firstLineFeed.location > 0 else { return "\n" }
        return source.character(at: firstLineFeed.location - 1) == 0x0D ? "\r\n" : "\n"
    }
}
