/**
 * File: EmbedMoveEditing.swift
 * ----------------------------
 * Layer: Core
 * Description: Moving an embed of a note by touch, as Markdown only: the places a lifted embed can be let go
 *              (between blocks, between a list's items), the edit that moves its line there, out of a list, a
 *              callout or a row of pictures, the edit that puts one picture beside another, and the pictures a
 *              line holds.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import Foundation

/// What a long press on an embed in Live Preview lifts (Docs/Embed-moving-todo.md).
public enum MovedEmbed: Equatable, Sendable {
    /// A block that is an embed: its line, the list item holding it, a base's fenced lines, a web page's frame.
    case block(HandleBlock)
    /// An embed alone on a line of a callout's body: the line, from its start to the end of its text.
    case calloutLine(NSRange)
    /// One picture of a line of several (`![[a.png|300]] ![[b.png]]`): the line, from its start to the end of its
    /// text, and the picture's embed.
    case pictureInRow(line: NSRange, embed: NSRange)
}

/// A place a lifted embed can be let go, and what its line becomes there.
public struct EmbedDropPlace: Equatable, Sendable {
    public enum Container: Equatable, Sendable {
        /// A line of its own, set apart by blank lines as blocks are.
        case ownLine
        /// An item of a list, written after `prefix`: the indentation, marker and space of the item it goes before.
        case listItem(prefix: String)
        /// A line among the lines of a paragraph, as in a stack of pictures written one under another without blank
        /// lines (`![[a.jpg]]` then `![[b.jpg]]`): written with no blank line around it, so the stack stays one.
        case paragraphLine
    }

    /// The start of the block or item the embed goes before, or the end of the note.
    public let location: Int
    public let container: Container

    public init(location: Int, container: Container) {
        self.location = location
        self.container = container
    }
}

/// The half of a picture another picture is let go on.
public enum PictureSide: Equatable, Sendable {
    case left, right
}

/// The rules of moving embeds by touch (Docs/Embed-moving-todo.md, sections 1 and 2). An embed's text is
/// kept as written, its size, alt text and link form included; only the list marker or `>` it sits after
/// changes with the place it goes, and the blank lines around a block follow `BlockHandleEditing`.
public enum EmbedMoveEditing {
    // MARK: Places

    /// Every place `moved` can go, in note order: before any block outside it (as an item when the block is
    /// an item that follows another) and the end of the note. A place where letting go changes nothing, the
    /// embed's own or the one just after it, is left out. A callout's lines are no places: Live Preview draws a
    /// callout as one view over its lines, so no line could show where between them the embed would go.
    public static func places(for moved: MovedEmbed, in blocks: [HandleBlock], text: NSString) -> [EmbedDropPlace] {
        var places: [EmbedDropPlace] = []
        var starts = Set<Int>()
        for block in movableBlocks(blocks, in: text) where starts.insert(block.range.location).inserted {
            if case .block(let movedBlock) = moved, block.range.location >= movedBlock.range.location,
               block.range.location <= NSMaxRange(movedBlock.range) { continue }
            let container = isInsideParagraph(block.range.location, of: blocks) ? .paragraphLine : container(before: block, in: blocks, text: text)
            places.append(EmbedDropPlace(location: block.range.location, container: container))
        }
        if !starts.contains(text.length) { places.append(EmbedDropPlace(location: text.length, container: .ownLine)) }
        let taken = takenOut(moved, in: text)
        return places.filter { place in !leavesInPlace(taken, at: place) }.sorted { leftPlace, rightPlace in leftPlace.location < rightPlace.location }
    }

    /// Whether letting the embed go at `place` would put it back where it is: at its own start or just after
    /// it, as what it is now. A picture taken out of a row always changes its line.
    private static func leavesInPlace(_ taken: TakenOut, at place: EmbedDropPlace) -> Bool {
        guard let container = taken.container, container == place.container else { return false }
        return place.location == taken.range.location || place.location == NSMaxRange(taken.range)
    }

    /// A list item that follows another item of a list takes the moved line as an item of that list; any
    /// other block, a list's first item included, takes it as a line of its own before it.
    private static func container(before block: HandleBlock, in blocks: [HandleBlock], text: NSString) -> EmbedDropPlace.Container {
        guard block.kind == .listItem, let previous = lastTextLocation(before: block.range.location, in: text),
              blocks.contains(where: { other in other.kind == .listItem && NSLocationInRange(previous, other.range) }),
              let listLine = MarkdownListSyntax.listLine(firstLine(at: block.range.location, in: text)), listLine.isListItem,
              listLine.quotePrefix.isEmpty else { return .ownLine }
        return .listItem(prefix: listLine.indentation + listLine.marker + listLine.spacing)
    }

    /// The blocks an embed is lifted from and let go between: the note's blocks, with every paragraph that holds a line
    /// of embeds cut at those lines, as Live Preview draws each such line as a view of its own (pictures written one
    /// under another without blank lines are one paragraph in Markdown, and one picture of them is lifted alone). Each
    /// embed line becomes a block, and the text lines between them one block each run.
    public static func movableBlocks(_ blocks: [HandleBlock], in text: NSString) -> [HandleBlock] {
        blocks.flatMap { block -> [HandleBlock] in
            guard block.kind == .paragraph else { return [block] }
            var pieces: [HandleBlock] = []
            var textRun: NSRange?
            var location = block.range.location
            while location < NSMaxRange(block.range) {
                let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
                let lineEnd = min(BlockHandleEditing.contentEnd(of: lineRange, in: text), NSMaxRange(block.range))
                let line = NSRange(location: lineRange.location, length: lineEnd - lineRange.location)
                let lineText = text.substring(with: line)
                if textRun == nil, MarkdownBlockIdentifierSyntax.identifierOnOwnLine(lineText) != nil, let named = pieces.popLast() {
                    // An `^id` under an embed names it and goes with it.
                    pieces.append(HandleBlock(kind: .paragraph, range: NSUnionRange(named.range, line)))
                } else if isEmbedLine(lineText) {
                    if let run = textRun { pieces.append(HandleBlock(kind: .paragraph, range: run)) }
                    textRun = nil
                    pieces.append(HandleBlock(kind: .paragraph, range: line))
                } else {
                    textRun = textRun.map { run in NSRange(location: run.location, length: NSMaxRange(line) - run.location) } ?? line
                }
                location = NSMaxRange(lineRange)
            }
            if let run = textRun { pieces.append(HandleBlock(kind: .paragraph, range: run)) }
            return pieces.count > 1 ? pieces : [block]
        }
    }

    /// Whether Live Preview draws the line as an embed's view: a file or note embedded alone on it, or pictures side by
    /// side (`LivePreviewBlockScanner`).
    private static func isEmbedLine(_ line: String) -> Bool {
        if let embed = EmbedLocator.standaloneEmbed(onLine: line) { return embed.isBlockOfItsOwn }
        return LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line) != nil
    }

    /// Whether `location` starts a line of a paragraph after its first line.
    private static func isInsideParagraph(_ location: Int, of blocks: [HandleBlock]) -> Bool {
        blocks.contains { block in block.kind == .paragraph && block.range.location < location && location <= NSMaxRange(block.range) }
    }

    // MARK: Moving

    /// Moves the embed's line to `place` as one edit, the cursor at the start of the line after it, so the
    /// embed stays drawn. Nil when the move changes nothing.
    public static func moving(_ moved: MovedEmbed, to place: EmbedDropPlace, in text: NSString) -> MarkdownTextEdit? {
        guard place.location >= 0, place.location <= text.length else { return nil }
        let taken = takenOut(moved, in: text)
        guard place.location <= taken.range.location || place.location >= NSMaxRange(taken.range), !leavesInPlace(taken, at: place) else { return nil }
        let lineBreak = BlockHandleEditing.lineBreak(of: text)
        if case .block(let block) = moved, taken.container == .ownLine, place.container == .ownLine {
            // A block between blocks moves exactly as its handle moves it.
            guard let edit = BlockHandleEditing.moving(block, to: place.location, in: text) else { return nil }
            return withCursorAfterTheEmbed(edit, embedText: taken.embedText, in: text)
        }
        let remaining = NSMutableString(string: text)
        // A line taken out of a callout leaves the callout whole.
        remaining.replaceCharacters(in: taken.range, with: taken.container == nil ? "" : BlockHandleEditing.quoteSeparator(takingOut: taken.range, of: text))
        let location = place.location + (place.location >= NSMaxRange(taken.range) ? remaining.length - text.length : 0)
        let blankLine = taken.separator.isEmpty ? lineBreak : taken.separator
        let inserted: String
        let lineAfter: Int
        // On a line of its own the embed is indented as its handle would indent it there, or it would end a list item whose
        // text it is let go among.
        let indentedEmbed = BlockHandleEditing.indentedForItsPlace(HandleBlock(kind: .paragraph, range: taken.range), text: taken.embedText,
                                                                   at: location, in: remaining, lineBreak: lineBreak)
        switch place.container {
        case .listItem(let prefix):
            // Its own indentation behind the marker would make code of the embed.
            inserted = prefix + withLinesUnderTheItem(BlockHandleEditing.withIndentation("", taken.embedText), prefix: prefix) + lineBreak
            lineAfter = location + (inserted as NSString).length
        case .paragraphLine:
            let lineBelow = BlockHandleEditing.line(at: location, in: remaining)
            inserted = BlockHandleEditing.withIndentation(BlockHandleEditing.indentation(of: lineBelow), taken.embedText) + lineBreak
            lineAfter = location + (inserted as NSString).length
        case .ownLine where location >= remaining.length:
            // At the end: the note's text up to its last block, a blank line, the embed, then what the note ended with.
            let core = BlockHandleEditing.trimmed(NSRange(location: 0, length: remaining.length), in: remaining)
            let lead = core.length == 0 ? "" : lineBreak + blankLine
            let ending = text.substring(from: NSMaxRange(BlockHandleEditing.trimmed(NSRange(location: 0, length: text.length), in: text)))
            let result = remaining.substring(to: core.length) + lead + indentedEmbed + ending
            let selection = min(core.length + (lead + indentedEmbed as NSString).length + lineBreak.utf16.count, (result as NSString).length)
            return BlockHandleEditing.smallestEdit(from: text, to: result as NSString, selectionAfter: NSRange(location: selection, length: 0))
        case .ownLine:
            // Out of a list or callout, a blank line sets it apart from the line before too.
            let before = location > 0 && !isBlankLine(before: location, in: remaining) ? lineBreak : ""
            inserted = before + indentedEmbed + lineBreak + blankLine
            lineAfter = location + (before + indentedEmbed + lineBreak as NSString).length
        }
        remaining.insert(inserted, at: location)
        return BlockHandleEditing.smallestEdit(from: text, to: remaining, selectionAfter: NSRange(location: lineAfter, length: 0))
    }

    /// A block's move, whose cursor is at the block's start, with the cursor at the start of the line after the embed.
    /// Counted in lines: out of a list item, or into one, the lines take another indentation.
    private static func withCursorAfterTheEmbed(_ edit: MarkdownTextEdit, embedText: String, in text: NSString) -> MarkdownTextEdit {
        let result = text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        var lineAfter = edit.selectionAfter.location
        for _ in embedText.components(separatedBy: "\n") where lineAfter < result.length {
            lineAfter = NSMaxRange(result.lineRange(for: NSRange(location: lineAfter, length: 0)))
        }
        return MarkdownTextEdit(range: edit.range, replacement: edit.replacement, selectionAfter: NSRange(location: lineAfter, length: 0))
    }

    /// Puts the picture `moved` beside the picture whose embed is at `target`, on one line, on the side it was
    /// let go (`![[a.png|300]] ![[b.png]]`), as one edit; the cursor goes to the start of the line after.
    /// Nil when the target is the moved picture itself.
    public static func placing(_ moved: MovedEmbed, beside target: NSRange, on side: PictureSide, in text: NSString) -> MarkdownTextEdit? {
        let taken = takenOut(moved, in: text)
        let picture = taken.embedText.trimmingCharacters(in: .whitespaces)
        guard NSMaxRange(target) <= text.length, !picture.isEmpty, !picture.contains(where: \.isNewline),
              NSMaxRange(target) <= taken.range.location || target.location >= NSMaxRange(taken.range) else { return nil }
        let remaining = NSMutableString(string: text)
        remaining.deleteCharacters(in: taken.range)
        let targetStart = target.location >= NSMaxRange(taken.range) ? target.location - taken.range.length : target.location
        let insertion = side == .left ? (location: targetStart, text: picture + " ") : (location: targetStart + target.length, text: " " + picture)
        remaining.insert(insertion.text, at: insertion.location)
        let lineAfter = NSMaxRange(remaining.lineRange(for: NSRange(location: insertion.location, length: 0)))
        return BlockHandleEditing.smallestEdit(from: text, to: remaining, selectionAfter: NSRange(location: lineAfter, length: 0))
    }

    /// Where the moved embed's first line starts in the note `edit` makes of `text`, for an edit `moving` or
    /// `placing` made for `moved`: both put the cursor at the start of the line after the embed's last line (the
    /// joined row's, for `placing`), so the embed's lines count back from there.
    public static func movedLineStart(of moved: MovedEmbed, after edit: MarkdownTextEdit, in text: NSString) -> Int {
        let result = text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let embedText = takenOut(moved, in: text).embedText
        var lineCount = embedText.components(separatedBy: "\n").count
        var start = min(edit.selectionAfter.location, result.length)
        let closedUpText = withIdentifierClosedUp(embedText)
        if closedUpText != embedText, start > 0 {
            // In a list item the embed's `^id` came right under it, without the blank lines before it.
            let identifierLine = result.lineRange(for: NSRange(location: start - 1, length: 0)).location
            if identifierLine > 0, !isBlankLine(before: identifierLine, in: result) { lineCount = closedUpText.components(separatedBy: "\n").count }
        }
        for _ in 0..<lineCount where start > 0 {
            start = result.lineRange(for: NSRange(location: start - 1, length: 0)).location
        }
        return start
    }

    /// Moves the embed past the block before it (`isDown` false) or after it, as VoiceOver's Move Up and Move
    /// Down do: a line of its own stays one, passing a list or callout whole; an item or a callout's line steps
    /// to the next place of either kind. Nil at the top or bottom of the note.
    public static func movingPastNeighbour(_ moved: MovedEmbed, isDown: Bool, in blocks: [HandleBlock], text: NSString) -> MarkdownTextEdit? {
        let taken = takenOut(moved, in: text)
        var candidates = places(for: moved, in: blocks, text: text)
        if taken.container == .ownLine { candidates = candidates.filter { place in place.container == .ownLine } }
        let place = isDown ? candidates.first { place in place.location >= NSMaxRange(taken.range) }
                           : candidates.last { place in place.location <= taken.range.location }
        return place.flatMap { place in moving(moved, to: place, in: text) }
    }

    // MARK: Pictures of a line

    /// The embeds of the vault's pictures on the line at `location`, in order, their ranges counted in the
    /// note: what a line drawn as pictures side by side shows, one picture each. PDFs, audio and notes are left
    /// out, as they are drawn otherwise. The range of a picture that is a link is the link's, which moves with it.
    public static func pictureEmbeds(onLineAt location: Int, in text: NSString) -> [EmbedReference] {
        let lineStart = text.lineRange(for: NSRange(location: min(location, text.length), length: 0)).location
        let line = firstLine(at: lineStart, in: text)
        guard let pieces = EmbedLocator.imageLinePieces(onLine: line) ?? EmbedLocator.standaloneEmbed(onLine: line).map({ embed in [.image(embed)] })
        else { return [] }
        return pieces.compactMap { piece in
            guard case .image(let embed) = piece, isPicture(embed) else { return nil }
            let range = EmbedLocator.rangeWithItsLink(embed.range, in: line as NSString)
            return EmbedReference(target: embed.target, isWiki: embed.isWiki, displaySize: embed.displaySize,
                                  range: NSRange(location: lineStart + range.location, length: range.length), label: embed.label)
        }
    }

    /// The embeds of the vault's pictures on the lines of `range`, in order: what a callout's view draws, one picture
    /// each.
    public static func pictureEmbeds(inLinesOf range: NSRange, in text: NSString) -> [EmbedReference] {
        var embeds: [EmbedReference] = []
        var location = range.location
        while location < min(NSMaxRange(range), text.length) {
            embeds += pictureEmbeds(onLineAt: location, in: text)
            location = NSMaxRange(text.lineRange(for: NSRange(location: location, length: 0)))
        }
        return embeds
    }

    /// What lifting the picture `embed` takes: the picture alone when its line holds others, its line when it
    /// is alone on a line of a callout, nil when it is the block itself or sits among a callout line's text.
    public static func movedPicture(_ embed: EmbedReference, in block: HandleBlock, text: NSString) -> MovedEmbed? {
        let lineStart = text.lineRange(for: NSRange(location: embed.range.location, length: 0)).location
        let line = NSRange(location: lineStart, length: (firstLine(at: lineStart, in: text) as NSString).length)
        if pictureEmbeds(onLineAt: lineStart, in: text).count >= PictureRows.minimumPictureCount, block.kind != .callout {
            return .pictureInRow(line: line, embed: embed.range)
        }
        guard block.kind == .callout, line.location > block.range.location else { return nil }
        let lineText = text.substring(with: line)
        let afterMarkers = String(lineText.dropFirst(quotePrefix(of: lineText).count)).trimmingCharacters(in: .whitespaces)
        return afterMarkers == text.substring(with: embed.range) ? .calloutLine(line) : nil
    }

    /// Whether `moved` is a single picture, which can go beside another: a picture of a row, or a line holding
    /// one picture and nothing else.
    public static func isSinglePicture(_ moved: MovedEmbed, in text: NSString) -> Bool {
        if case .pictureInRow = moved { return true }
        let taken = takenOut(moved, in: text)
        let pictures = pictureEmbeds(onLineAt: takenStart(moved), in: text)
        return pictures.count == 1 && taken.embedText.trimmingCharacters(in: .whitespacesAndNewlines) == text.substring(with: pictures[0].range)
    }

    // MARK: Taking out

    /// What leaves the note when an embed is moved, and what goes in at its place.
    private struct TakenOut {
        let range: NSRange
        /// The embed's text without the list marker or `>` it sat after.
        let embedText: String
        /// The blank lines that set the block apart, which go with it to a line of its own.
        let separator: String
        /// What the embed's line is where it stands; nil for a callout's line or a picture of a row, which every
        /// place changes.
        let container: EmbedDropPlace.Container?
    }

    private static func takenOut(_ moved: MovedEmbed, in text: NSString) -> TakenOut {
        switch moved {
        case .block(let block):
            if block.kind == .paragraph, hasTextLineBeside(block.range, in: text) {
                // A line of a stack of pictures: the line alone, so the lines around it stay one paragraph.
                return TakenOut(range: wholeLine(block.range, in: text), embedText: text.substring(with: block.range), separator: "", container: .paragraphLine)
            }
            let unit = BlockHandleEditing.movingUnit(of: block, in: text)
            guard block.kind == .listItem, let listLine = MarkdownListSyntax.listLine(firstLine(at: block.range.location, in: text)),
                  listLine.isListItem, listLine.quotePrefix.isEmpty else {
                return TakenOut(range: unit.range, embedText: unit.blockText, separator: unit.separator, container: .ownLine)
            }
            let embedText = withIdentifierClosedUp(withoutListPrefix(unit.blockText, prefixLength: listLine.prefixLength))
            return TakenOut(range: unit.range, embedText: embedText, separator: unit.separator,
                            container: .listItem(prefix: listLine.indentation + listLine.marker + listLine.spacing))
        case .calloutLine(let line):
            let lineText = text.substring(with: line)
            let prefix = quotePrefix(of: lineText)
            return TakenOut(range: wholeLine(line, in: text), embedText: String(lineText.dropFirst(prefix.count)), separator: "", container: nil)
        case .pictureInRow(let line, let embed):
            return TakenOut(range: pictureWithItsSpace(embed, onLine: line, in: text), embedText: text.substring(with: embed), separator: "", container: nil)
        }
    }

    private static func takenStart(_ moved: MovedEmbed) -> Int {
        switch moved {
        case .block(let block): block.range.location
        case .calloutLine(let line): line.location
        case .pictureInRow(_, let embed): embed.location
        }
    }

    /// A list item's lines without its marker: the first line from its text on, the lines under it without the
    /// indentation that put them in the item.
    private static func withoutListPrefix(_ itemText: String, prefixLength: Int) -> String {
        var lines = itemText.components(separatedBy: "\n")
        lines[0] = (lines[0] as NSString).substring(from: min(prefixLength, (lines[0] as NSString).length))
        for index in lines.indices.dropFirst() {
            let indentation = lines[index].prefix { character in character == " " || character == "\t" }.count
            lines[index] = String(lines[index].dropFirst(min(indentation, prefixLength)))
        }
        return lines.joined(separator: "\n")
    }

    /// An embed of several lines, a base's fenced lines or a web page's frame, as the text of an item written after
    /// `prefix`: its lines after the first are indented under the item's text, without which they end the item, and a
    /// base's closing fence opened a block of code to the end of the note. An `^id` under a blank line comes right under
    /// the embed: after a blank line in a list it names the whole list.
    private static func withLinesUnderTheItem(_ embedText: String, prefix: String) -> String {
        let indentation = String(prefix.prefix { character in character == " " || character == "\t" })
        let itemIndentation = indentation + String(repeating: " ", count: prefix.utf16.count - indentation.utf16.count)
        let text = withIdentifierClosedUp(embedText) as NSString
        var lines = ""
        var location = 0
        while location < text.length {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(lineRange)
            if lineRange.location > 0, !BlockHandleEditing.isBlank(lineRange, in: text) { lines += itemIndentation }
            lines += text.substring(with: lineRange)
        }
        return lines
    }

    /// The embed's text without the blank lines before an `^id` on its last line.
    private static func withIdentifierClosedUp(_ embedText: String) -> String {
        let text = embedText as NSString
        let lastLineStart = text.lineRange(for: NSRange(location: text.length, length: 0)).location
        guard MarkdownBlockIdentifierSyntax.identifierOnOwnLine(text.substring(from: lastLineStart)) != nil else { return embedText }
        let blanksStart = BlockHandleEditing.startOfBlankLines(before: lastLineStart, in: text)
        return text.replacingCharacters(in: NSRange(location: blanksStart, length: lastLineStart - blanksStart), with: "")
    }

    /// The line with its line break, or, for the note's last line, with the line break before it.
    private static func wholeLine(_ line: NSRange, in text: NSString) -> NSRange {
        let lineRange = text.lineRange(for: line)
        guard NSMaxRange(lineRange) == NSMaxRange(line), line.location > 0 else { return lineRange }
        let previousLine = text.lineRange(for: NSRange(location: line.location - 1, length: 0))
        let start = BlockHandleEditing.contentEnd(of: previousLine, in: text)
        return NSRange(location: start, length: NSMaxRange(line) - start)
    }

    /// A picture of a row with the spaces that part it from the picture before it, or, for the row's first
    /// picture, from the one after it: the row keeps one space between the pictures that stay.
    private static func pictureWithItsSpace(_ embed: NSRange, onLine line: NSRange, in text: NSString) -> NSRange {
        let lineText = text.substring(with: line)
        let contentStart = line.location + (MarkdownListSyntax.listLine(lineText).map { listLine in listLine.isListItem ? listLine.prefixLength : 0 } ?? 0)
        var start = embed.location
        while start > contentStart, isSpace(text.character(at: start - 1)) { start -= 1 }
        if start > contentStart { return NSRange(location: start, length: NSMaxRange(embed) - start) }
        var end = NSMaxRange(embed)
        while end < NSMaxRange(line), isSpace(text.character(at: end)) { end += 1 }
        return NSRange(location: embed.location, length: end - embed.location)
    }

    // MARK: Lines

    private static func isPicture(_ embed: EmbedReference) -> Bool {
        DocumentKind(fileExtension: (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension) == .image
    }

    /// The text of the line starting at `location`, without its line break.
    private static func firstLine(at location: Int, in text: NSString) -> String {
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        return text.substring(with: NSRange(location: lineRange.location, length: BlockHandleEditing.contentEnd(of: lineRange, in: text) - lineRange.location))
    }

    /// The `>` markers a line of a quote or callout starts with, each with the space after it.
    private static func quotePrefix(of line: String) -> String {
        var prefix = String(line.prefix { character in character == " " || character == "\t" })
        var rest = line.dropFirst(prefix.count)
        while rest.first == ">" {
            prefix.append(">")
            rest = rest.dropFirst()
            if rest.first == " " {
                prefix.append(" ")
                rest = rest.dropFirst()
            }
        }
        return prefix
    }

    /// The last character before `location` that is not white space; nil at the note's start.
    private static func lastTextLocation(before location: Int, in text: NSString) -> Int? {
        var index = location - 1
        while index >= 0, let scalar = Unicode.Scalar(text.character(at: index)), CharacterSet.whitespacesAndNewlines.contains(scalar) { index -= 1 }
        return index >= 0 ? index : nil
    }

    /// Whether the line right before `range` or right after it holds text, so the lines of `range` are lines of a
    /// paragraph rather than a block set apart by blank lines.
    private static func hasTextLineBeside(_ range: NSRange, in text: NSString) -> Bool {
        let lines = text.lineRange(for: range)
        func isTextLine(at location: Int) -> Bool {
            !BlockHandleEditing.isBlank(text.lineRange(for: NSRange(location: location, length: 0)), in: text)
        }
        return (lines.location > 0 && isTextLine(at: lines.location - 1)) || (NSMaxRange(lines) < text.length && isTextLine(at: NSMaxRange(lines)))
    }

    private static func isBlankLine(before location: Int, in text: NSString) -> Bool {
        BlockHandleEditing.isBlank(text.lineRange(for: NSRange(location: location - 1, length: 0)), in: text)
    }

    private static func isSpace(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x09 }
}

extension LivePreviewBlock.Kind {
    /// Whether Live Preview's view of the block is an embed a long press lifts and moves: a file or note embedded on
    /// its line (a picture, PDF, video, audio, note, section or canvas), a line of pictures, a base or a web page.
    public var isMovedByTouch: Bool {
        switch self {
        case .embed, .imageLine, .baseDefinition, .webFrame: true
        case .frontmatter, .table, .mathBlock, .horizontalRule, .callout, .pluginCodeBlock, .mermaidDiagram, .htmlTable: false
        }
    }
}
