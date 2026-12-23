/**
 * File: BlockHandleEditing.swift
 * ------------------------------
 * Layer: Core
 * Description: The blocks a block handle acts on (a heading with its section, a list item with its nested items, a
 *              paragraph, a quote or callout, a table, code, math or a rule), and the edits that move, duplicate,
 *              delete or turn one into another kind, as Markdown only.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation

/// A block of a note that a handle shows beside, drags and turns into another kind.
public struct HandleBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph, listItem, heading(level: Int), quote, callout, table, code, math, rule

        /// Paragraphs and list items turn into headings, quotes, callouts and tasks; a heading
        /// changes its level or becomes body text; the others keep their kind.
        public var turnsIntoOtherKinds: Bool {
            switch self {
            case .paragraph, .listItem, .heading: true
            case .quote, .callout, .table, .code, .math, .rule: false
            }
        }
    }

    public let kind: Kind
    /// From the start of the block's first line to the end of its last line's text, without
    /// the line break: a heading's covers its section, as folding knows it, without the blank
    /// lines before the next heading, and a list item's its nested items. A block's `^id` is
    /// part of it, on its last line or on a line of its own, as links name the block by it.
    public let range: NSRange

    public init(kind: Kind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

/// The rules of block handles (Docs/Slash-menu-and-block-handles-todo.md, sections 2 and 3),
/// the same on the Mac and the iPad.
public enum BlockHandleEditing {
    /// Every block a handle can act on, in the order of their first lines; a heading's section
    /// holds the blocks under it, which are listed too.
    public static func blocks(in text: String) -> [HandleBlock] {
        let source = text as NSString
        var blocks: [HandleBlock] = []
        var listIdentifierRanges: [NSRange: NSRange] = [:]
        for noteBlock in NoteBlocks.blocks(in: text) {
            let range = noteBlock.identifierRange.map { identifierRange in NSUnionRange(noteBlock.range, identifierRange) } ?? noteBlock.range
            switch noteBlock.kind {
            case .list: listIdentifierRanges[noteBlock.range] = noteBlock.identifierRange
            case .listItem: blocks.append(HandleBlock(kind: .listItem, range: withNestedLines(range, in: source)))
            case .paragraph: blocks.append(HandleBlock(kind: .paragraph, range: range))
            case .table: blocks.append(HandleBlock(kind: .table, range: range))
            case .code: blocks.append(HandleBlock(kind: .code, range: range))
            case .math: blocks.append(HandleBlock(kind: .math, range: range))
            case .quote:
                blocks.append(HandleBlock(kind: isCallout(noteBlock.text) ? .callout : .quote, range: range))
            }
        }
        // The only item of a list takes the list's `^id` along: without the item it would name the block above.
        blocks = blocks.map { block in
            guard block.kind == .listItem, let identifierRange = listIdentifierRanges[block.range] else { return block }
            return HandleBlock(kind: .listItem, range: NSUnionRange(block.range, identifierRange))
        }
        blocks += headingsAndRules(in: source)
        return blocks.sorted { leftBlock, rightBlock in
            leftBlock.range.location != rightBlock.range.location
                ? leftBlock.range.location < rightBlock.range.location : leftBlock.range.length > rightBlock.range.length
        }
    }

    /// The innermost block holding `location`: a paragraph under a heading rather than the
    /// heading's section, a nested list item rather than the item it is nested in.
    public static func block(at location: Int, in blocks: [HandleBlock]) -> HandleBlock? {
        blocks.filter { block in block.range.location <= location && location <= NSMaxRange(block.range) }
            .min { leftBlock, rightBlock in leftBlock.range.length < rightBlock.range.length }
    }

    /// Where a dragged block can go: before any block that is not inside it, or at the end of
    /// the note. Dropping at its own place, or just after itself, changes nothing. Only a list item goes before a nested
    /// item: any other block there ends the list, and the nested items after it would be shown as code. A heading goes
    /// nowhere in a list item, where it would be indented and no heading any more.
    public static func destinations(for block: HandleBlock, in blocks: [HandleBlock], textLength: Int) -> [Int] {
        var starts = Set([textLength])
        var listItemEnd = 0
        let isHeading = if case .heading = block.kind { true } else { false }
        for other in blocks {
            let isInListItem = other.range.location < listItemEnd
            if other.kind == .listItem { listItemEnd = max(listItemEnd, NSMaxRange(other.range)) }
            if block.kind == .listItem || !isInListItem || (other.kind != .listItem && !isHeading) { starts.insert(other.range.location) }
        }
        return starts.filter { start in start < block.range.location || start > NSMaxRange(block.range) }.sorted()
    }

    // MARK: Moving

    /// Moves `block` so it starts at `destination` (the start of another block, or the end of
    /// the note), with the blank lines that set it apart, as one edit whose selection is the
    /// moved block's start. A list item takes another indentation where its own would not make it an item. Nil when the
    /// move changes nothing.
    public static func moving(_ block: HandleBlock, to destination: Int, in text: NSString) -> MarkdownTextEdit? {
        guard destination >= 0, destination <= text.length, NSMaxRange(block.range) <= text.length,
              destination < block.range.location || destination > endOfBlankLines(from: NSMaxRange(text.lineRange(for: block.range)), in: text)
        else { return nil }
        let unit = movingUnit(of: block, in: text)
        let leftSeparator = separator(takingOut: block, lines: unit.range, of: text)
        let withoutBlock = text.replacingCharacters(in: unit.range, with: leftSeparator) as NSString
        var remaining = fencingCode(leftUnderAListAt: unit.range.location + leftSeparator.utf16.count, in: withoutBlock, takingOut: unit.range, of: text)
        // A place below the block moves by what was taken out above it.
        let shiftedDestination = destination > unit.range.location ? destination - text.length + remaining.length : destination
        let lineBreak = lineBreak(of: text)
        if block.kind == .listItem { remaining = fencingCode(at: shiftedDestination, in: remaining, lineBreak: lineBreak) }
        let moved = codeInAListItem(block, text: unit.blockText, in: text) ?? (block, unit.blockText)
        let blockText = block.kind == .listItem ? reindented(unit.blockText, at: shiftedDestination, in: remaining)
            : indentedForItsPlace(moved.block, text: moved.blockText, at: shiftedDestination, in: remaining, lineBreak: lineBreak)
        let firstLine = line(at: 0, in: blockText as NSString)
        if shiftedDestination >= remaining.length {
            // At the end: the note's text up to its last block, the separation, the block, then
            // the line breaks and blank lines the note ended with.
            let core = trimmed(NSRange(location: 0, length: remaining.length), in: remaining)
            let lead = core.length == 0 ? ""
                : lineBreak + separator(unit.separator, between: line(at: core.length, in: remaining), and: firstLine, lineBreak: lineBreak)
            let ending = text.substring(from: NSMaxRange(trimmed(NSRange(location: 0, length: text.length), in: text)))
            let result = remaining.substring(to: core.length) + lead + blockText + ending
            return edit(from: text, to: result as NSString, moving: block, from: unit.range.location + leftSeparator.utf16.count,
                        to: NSRange(location: core.length + lead.utf16.count, length: blockText.utf16.count))
        }
        // Dropped right under a line of text, as between two list items, a paragraph would go on with that line.
        let leadingSeparator = touchesText(aboveLineAt: shiftedDestination, in: remaining)
            ? separator("", between: line(at: shiftedDestination - 1, in: remaining), and: firstLine, lineBreak: lineBreak) : ""
        let lastLine = line(at: blockText.utf16.count, in: blockText as NSString)
        let movedText = leadingSeparator + blockText + lineBreak
            + separator(unit.separator, between: lastLine, and: line(at: shiftedDestination, in: remaining), lineBreak: lineBreak)
        let result = remaining.replacingCharacters(in: NSRange(location: shiftedDestination, length: 0), with: movedText) as NSString
        let oldPlace = unit.range.location + leftSeparator.utf16.count + (destination > unit.range.location ? 0 : movedText.utf16.count)
        return edit(from: text, to: result, moving: block, from: oldPlace,
                    to: NSRange(location: shiftedDestination + leadingSeparator.utf16.count, length: blockText.utf16.count))
    }

    /// The blank lines between two lines a move brings together: those the block had, or one where the lower line would
    /// otherwise go on with the upper one's paragraph or list item.
    private static func separator(_ separator: String, between upperLine: String, and lowerLine: String, lineBreak: String) -> String {
        separator.isEmpty && !standsApart(lowerLine, under: upperLine) ? lineBreak : separator
    }

    /// Whether `lowerLine` right under `upperLine` still starts a block of its own: a heading, text under one, and an
    /// item under another item or its nested lines.
    private static func standsApart(_ lowerLine: String, under upperLine: String) -> Bool {
        if MarkdownHeadingSyntax.level(of: lowerLine) != nil || MarkdownHeadingSyntax.level(of: upperLine) != nil { return true }
        return MarkdownListSyntax.isListItem(lowerLine) && (MarkdownListSyntax.isListItem(upperLine) || ListItemContainers.leadingColumns(of: upperLine) > 0)
    }

    /// The blank line that keeps the quotes or callouts above and below `range` two, once its lines are taken out.
    static func quoteSeparator(takingOut range: NSRange, of text: NSString) -> String {
        guard range.location > 0, NSMaxRange(range) < text.length, line(at: range.location - 1, in: text).hasPrefix(">"),
              line(at: NSMaxRange(range), in: text).hasPrefix(">") else { return "" }
        return lineBreak(of: text)
    }

    /// The text of the line holding `location`, without its line break.
    static func line(at location: Int, in text: NSString) -> String {
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        return text.substring(with: NSRange(location: lineRange.location, length: contentEnd(of: lineRange, in: text) - lineRange.location))
    }

    /// Whether the line that starts at `location` has text right above it, the note's properties aside.
    static func touchesText(aboveLineAt location: Int, in text: NSString) -> Bool {
        guard location > 0, location != FrontmatterLocator.length(in: text) else { return false }
        return !isBlank(text.lineRange(for: NSRange(location: location - 1, length: 0)), in: text)
    }

    /// Whether text stands right above the block's lines or right below them, with no blank line between: an item of a
    /// list, or a paragraph right under its heading.
    private static func touchesText(_ block: HandleBlock, in text: NSString) -> (above: Bool, below: Bool) {
        let blockEnd = NSMaxRange(text.lineRange(for: block.range))
        return (touchesText(aboveLineAt: block.range.location, in: text), blockEnd < text.length && endOfBlankLines(from: blockEnd, in: text) == blockEnd)
    }

    /// What a move takes out of the note and puts back: the block's lines and the blank lines
    /// after it, or before it for the note's last block. Blank lines on one side only stay: they set the text on that
    /// side apart from the text on the other, as those after a list do once its last item is gone.
    static func movingUnit(of block: HandleBlock, in text: NSString) -> (range: NSRange, blockText: String, separator: String) {
        let blockText = text.substring(with: block.range)
        let blockLines = text.lineRange(for: block.range)
        let blockEnd = NSMaxRange(blockLines)
        let followingBlanksEnd = endOfBlankLines(from: blockEnd, in: text)
        let touches = touchesText(block, in: text)
        // An item beside another keeps no blank line, though one follows its list.
        let isTightItem = block.kind == .listItem && (touches.above || touches.below)
        if followingBlanksEnd > blockEnd {
            let unitEnd = touches.above && followingBlanksEnd < text.length ? blockEnd : followingBlanksEnd
            return (NSRange(location: block.range.location, length: unitEnd - block.range.location), blockText,
                    isTightItem ? "" : text.substring(with: NSRange(location: blockEnd, length: followingBlanksEnd - blockEnd)))
        }
        let precedingBlanksStart = startOfBlankLines(before: block.range.location, in: text)
        if touches.below, precedingBlanksStart < block.range.location {
            return (NSRange(location: block.range.location, length: blockEnd - block.range.location), blockText,
                    isTightItem ? "" : text.substring(with: NSRange(location: precedingBlanksStart, length: block.range.location - precedingBlanksStart)))
        }
        let hasLineBreak = blockEnd > NSMaxRange(block.range)
        if precedingBlanksStart < block.range.location {
            let separator = text.substring(with: NSRange(location: precedingBlanksStart, length: block.range.location - precedingBlanksStart))
            // The note's last line without a line break: the break before the blank lines goes
            // too, so the note still ends without one.
            let lineBeforeBlanks = text.lineRange(for: NSRange(location: precedingBlanksStart - 1, length: 0))
            let start = hasLineBreak ? precedingBlanksStart : contentEnd(of: lineBeforeBlanks, in: text)
            return (NSRange(location: start, length: blockEnd - start), blockText, separator)
        }
        guard !hasLineBreak, block.range.location > 0 else {
            return (NSRange(location: block.range.location, length: blockEnd - block.range.location), blockText, "")
        }
        // The note's last line without a line break: the break before it goes with it.
        let previousLine = text.lineRange(for: NSRange(location: block.range.location - 1, length: 0))
        let previousContentEnd = contentEnd(of: previousLine, in: text)
        return (NSRange(location: previousContentEnd, length: blockEnd - previousContentEnd), blockText, "")
    }

    // MARK: Duplicating, deleting, callouts

    /// Every `^id` inside the block, from the end of the text it names, in note order.
    private static func identifierRanges(in block: HandleBlock, of text: NSString) -> [NSRange] {
        NoteBlocks.blocks(in: text as String).compactMap { noteBlock in
            guard let identifierRange = noteBlock.identifierRange, NSMaxRange(noteBlock.range) >= block.range.location,
                  NSMaxRange(identifierRange) <= NSMaxRange(block.range) else { return nil }
            return NSRange(location: NSMaxRange(noteBlock.range), length: NSMaxRange(identifierRange) - NSMaxRange(noteBlock.range))
        }
    }

    /// The block's range up to an `^id` at its end, which keeps its place when the block's lines get marks of their own.
    public static func rangeBeforeIdentifier(of block: HandleBlock, in text: NSString) -> NSRange {
        guard let last = identifierRanges(in: block, of: text).last, NSMaxRange(last) == NSMaxRange(block.range) else { return block.range }
        return NSRange(location: block.range.location, length: last.location - block.range.location)
    }

    /// A copy of the block right after it, with the same separation, the cursor at the copy. The copy has no `^id`: one
    /// identifier names one block. A blank line keeps the two apart where the copy would go on with the block, and the
    /// text right under the block apart from the copy when only the `^id` parted them.
    public static func duplicating(_ block: HandleBlock, in text: NSString) -> MarkdownTextEdit {
        let lineBreak = lineBreak(of: text)
        let end = NSMaxRange(block.range)
        let copy = NSMutableString(string: text.substring(with: block.range))
        for range in identifierRanges(in: block, of: text).reversed() {
            copy.deleteCharacters(in: NSRange(location: range.location - block.range.location, length: range.length))
        }
        let blankLines = isSeparatedByBlankLines(block, in: text) ? lineBreak : ""
        let separation = lineBreak + separator(blankLines, between: line(at: end, in: text), and: line(at: 0, in: copy), lineBreak: lineBreak)
        let nextLine = NSMaxRange(text.lineRange(for: block.range))
        let hidesIdentifier = NSMaxRange(rangeBeforeIdentifier(of: block, in: text)) < end
        let ending = hidesIdentifier && touchesText(block, in: text).below
            ? separator("", between: line(at: copy.length, in: copy), and: line(at: nextLine, in: text), lineBreak: lineBreak) : ""
        let edit = MarkdownTextEdit(range: NSRange(location: end, length: 0), replacement: separation + (copy as String) + ending,
                                    selectionAfter: NSRange(location: end + separation.utf16.count, length: 0))
        guard block.kind == .rule, block.range.location == 0 else { return edit }
        // The copy of a rule on the note's first line would close properties that the first one opens.
        let result = text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return smallestEdit(from: text, to: result, selectionAfter: edit.selectionAfter) ?? edit
    }

    /// Takes the block out with the blank lines that set it apart, the cursor where it was.
    public static func deleting(_ block: HandleBlock, in text: NSString) -> MarkdownTextEdit {
        let unit = movingUnit(of: block, in: text)
        let leftSeparator = separator(takingOut: block, lines: unit.range, of: text)
        let withoutBlock = text.replacingCharacters(in: unit.range, with: leftSeparator) as NSString
        let (result, addedLength) = keepingOutOfProperties(withoutBlock, madeFrom: text)
        if addedLength > 0 {
            // Only the note's first block leaves a rule on the first line, so the empty line takes the block's place.
            return MarkdownTextEdit(range: unit.range, replacement: result.substring(to: addedLength),
                                    selectionAfter: NSRange(location: addedLength, length: 0))
        }
        let cursor = min(unit.range.location, text.length - unit.range.length)
        let withCodeFenced = fencingCode(leftUnderAListAt: unit.range.location + leftSeparator.utf16.count, in: withoutBlock, takingOut: unit.range, of: text)
        if withCodeFenced != withoutBlock,
           let edit = smallestEdit(from: text, to: withCodeFenced, selectionAfter: NSRange(location: cursor, length: 0)) { return edit }
        let edit = MarkdownTextEdit(range: unit.range, replacement: leftSeparator, selectionAfter: NSRange(location: cursor, length: 0))
        // The items after a deleted one move up a number, as when it is deleted with the keyboard.
        return block.kind == .listItem ? MarkdownEditing.renumberingListsBeside(edit, in: text, tabSize: 4) : edit
    }

    /// Makes the block's lines a note callout, as Obsidian writes one: `> [!note]` above them,
    /// each line quoted. A blank line keeps a quote right under the block out of the callout.
    public static func turningIntoCallout(_ block: HandleBlock, in text: NSString) -> MarkdownTextEdit {
        let lineBreak = lineBreak(of: text)
        let range = rangeBeforeIdentifier(of: block, in: text)
        // Split at the line feed alone, so every line keeps the break it has: a Windows note can hold lines that end in one.
        let lines = text.substring(with: range).components(separatedBy: "\n")
        let callout = "> [!note]" + lineBreak + lines.map { line in (line.isEmpty || line == "\r" ? ">" : "> ") + line }.joined(separator: "\n")
        let end = NSMaxRange(block.range), nextLine = NSMaxRange(text.lineRange(for: block.range))
        if nextLine < text.length, line(at: nextLine, in: text).hasPrefix(">") {
            let identifier = text.substring(with: NSRange(location: NSMaxRange(range), length: end - NSMaxRange(range)))
            return MarkdownTextEdit(range: block.range, replacement: callout + identifier + lineBreak,
                                    selectionAfter: NSRange(location: range.location + callout.utf16.count, length: 0))
        }
        return MarkdownTextEdit(range: range, replacement: callout,
                                selectionAfter: NSRange(location: range.location + callout.utf16.count, length: 0))
    }

    // MARK: Lines

    /// Whether a quote's first line opens a callout, `> [!type]`.
    private static func isCallout(_ quoteText: String) -> Bool {
        let firstLine = quoteText.prefix { character in !character.isNewline }
        return firstLine.drop { character in character == ">" || character == " " || character == "\t" }.hasPrefix("[!")
    }

    /// Headings with their sections, as folding finds them, and thematic breaks, outside code. The `---` under a line of
    /// text is no rule: it makes that line a heading, and is no place to drop a block above.
    private static func headingsAndRules(in source: NSString) -> [HandleBlock] {
        var blocks: [HandleBlock] = []
        var fences = CodeFenceTracker()
        var headingStarts: [(location: Int, level: Int)] = []
        var lineAbove = ""
        var location = FrontmatterLocator.length(in: source)
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let content = source.substring(with: NSRange(location: location, length: contentEnd(of: lineRange, in: source) - location))
            if !fences.isCodeLine(untrimmedLine: content) {
                if let level = MarkdownHeadingSyntax.level(of: content) {
                    headingStarts.append((location, level))
                } else if MarkdownListSyntax.isThematicBreak(content), !content.hasPrefix(" "),
                          MarkdownHeadingSyntax.setextHeadingLevel(ofLine: lineAbove, nextLine: content) == nil {
                    blocks.append(HandleBlock(kind: .rule, range: NSRange(location: location, length: content.utf16.count)))
                }
                lineAbove = content
            } else {
                lineAbove = ""
            }
            location = NSMaxRange(lineRange)
        }
        for (position, heading) in headingStarts.enumerated() {
            // The section ends before the next heading of the same or a higher level.
            let sectionEnd = headingStarts[(position + 1)...].first { next in next.level <= heading.level }?.location ?? source.length
            let section = trimmed(NSRange(location: heading.location, length: sectionEnd - heading.location), in: source)
            blocks.append(HandleBlock(kind: .heading(level: heading.level), range: section))
        }
        return blocks
    }

    /// A list item's lines with the lines nested under it: those indented deeper than its
    /// marker, blank lines between them included.
    private static func withNestedLines(_ itemRange: NSRange, in text: NSString) -> NSRange {
        let itemColumns = ListItemContainers.leadingColumns(of: text.substring(with: text.lineRange(for: NSRange(location: itemRange.location, length: 0))))
        var end = NSMaxRange(itemRange)
        var location = NSMaxRange(text.lineRange(for: NSRange(location: max(NSMaxRange(itemRange) - 1, itemRange.location), length: 0)))
        while location < text.length {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: lineRange)
            if !isBlank(lineRange, in: text) {
                guard ListItemContainers.leadingColumns(of: line) > itemColumns else { break }
                end = contentEnd(of: lineRange, in: text)
            }
            location = NSMaxRange(lineRange)
        }
        return NSRange(location: itemRange.location, length: end - itemRange.location)
    }

    /// `range` without the line breaks and blank lines at its end.
    static func trimmed(_ range: NSRange, in text: NSString) -> NSRange {
        var end = NSMaxRange(range)
        while end > range.location, let scalar = Unicode.Scalar(text.character(at: end - 1)), CharacterSet.whitespacesAndNewlines.contains(scalar) {
            end -= 1
        }
        return NSRange(location: range.location, length: end - range.location)
    }

    private static func isSeparatedByBlankLines(_ block: HandleBlock, in text: NSString) -> Bool {
        let touches = touchesText(block, in: text)
        if block.kind == .listItem, touches.above || touches.below { return false }
        let blockEnd = NSMaxRange(text.lineRange(for: block.range))
        return endOfBlankLines(from: blockEnd, in: text) > blockEnd || startOfBlankLines(before: block.range.location, in: text) < block.range.location
    }

    /// Where the blank lines starting at `location` (a line start) end.
    static func endOfBlankLines(from location: Int, in text: NSString) -> Int {
        var end = location
        while end < text.length {
            let lineRange = text.lineRange(for: NSRange(location: end, length: 0))
            guard isBlank(lineRange, in: text) else { break }
            end = NSMaxRange(lineRange)
        }
        return end
    }

    /// Where the blank lines right before the line starting at `location` start.
    static func startOfBlankLines(before location: Int, in text: NSString) -> Int {
        var start = location
        while start > 0 {
            let previousLine = text.lineRange(for: NSRange(location: start - 1, length: 0))
            guard isBlank(previousLine, in: text), previousLine.location > 0 else { break }
            // A blank line counts only when a line with text comes before it.
            start = previousLine.location
        }
        return start
    }

    static func isBlank(_ lineRange: NSRange, in text: NSString) -> Bool {
        text.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func contentEnd(of lineRange: NSRange, in text: NSString) -> Int {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location, [0x0A, 0x0D].contains(text.character(at: end - 1)) { end -= 1 }
        return end
    }

    static func lineBreak(of text: NSString) -> String {
        text.range(of: "\r\n").location != NSNotFound ? "\r\n" : "\n"
    }

    /// The one edit that turns `text` into `result`: the part between what they share at the
    /// start and at the end. A rule that comes first in the note keeps an empty line above it.
    static func smallestEdit(from text: NSString, to result: NSString, selectionAfter: NSRange) -> MarkdownTextEdit? {
        guard text != result else { return nil }
        let (result, addedLength) = keepingOutOfProperties(result, madeFrom: text)
        let shortestLength = min(text.length, result.length)
        var prefix = 0
        while prefix < shortestLength, text.character(at: prefix) == result.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < shortestLength - prefix, text.character(at: text.length - 1 - suffix) == result.character(at: result.length - 1 - suffix) { suffix += 1 }
        // Two emoji can share one half of their character: the edit holds both halves, as half a character is no text.
        if prefix > 0, UTF16.isLeadSurrogate(text.character(at: prefix - 1)) { prefix -= 1 }
        if suffix > 0, UTF16.isTrailSurrogate(text.character(at: text.length - suffix)) { suffix -= 1 }
        let range = NSRange(location: prefix, length: text.length - suffix - prefix)
        let replacement = result.substring(with: NSRange(location: prefix, length: result.length - suffix - prefix))
        return MarkdownTextEdit(range: range, replacement: replacement,
                                selectionAfter: NSRange(location: selectionAfter.location + addedLength, length: selectionAfter.length))
    }
}
