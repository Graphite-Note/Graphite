/**
 * File: MarkdownEditing.swift
 * ---------------------------
 * Layer: Core
 * Description: Obsidian's editing commands on a note's text, each as one edit that leaves the rest unchanged.
 *
 * Authors: Bahey Shalash
 * Version: 1.8
 * Date: 24/12/2026
 */

import Foundation

/// One replacement in note text, with where the selection goes afterwards.
public struct MarkdownTextEdit: Equatable, Sendable {
    /// The range of the original text that is replaced.
    public let range: NSRange
    public let replacement: String
    /// The selection after the edit, in the edited text.
    public let selectionAfter: NSRange

    public init(range: NSRange, replacement: String, selectionAfter: NSRange) {
        self.range = range; self.replacement = replacement; self.selectionAfter = selectionAfter
    }

    /// Whether the edit leaves `text` other than it is. One that does not, as Outdent of a line without an indent makes, only
    /// moves the selection: made as an edit it was a step of Undo that took nothing back.
    public func changesText(_ text: NSString) -> Bool {
        let newText = replacement as NSString
        guard newText.length == range.length, NSMaxRange(range) <= text.length else { return true }
        return !newText.isEqual(to: text.substring(with: range))
    }

    /// The same edit made elsewhere than where the person writes: `selection` stays on its text, and one inside the
    /// replaced text keeps its place as far as the new text reaches.
    public func keepingSelection(_ selection: NSRange) -> MarkdownTextEdit {
        let replacementLength = (replacement as NSString).length
        func moved(_ location: Int) -> Int {
            if location <= range.location { return location }
            if location >= NSMaxRange(range) { return location + replacementLength - range.length }
            return min(location, range.location + replacementLength)
        }
        let start = moved(selection.location)
        return MarkdownTextEdit(range: range, replacement: replacement,
                                selectionAfter: NSRange(location: start, length: moved(NSMaxRange(selection)) - start))
    }
}

/// Line-based editing commands, like Obsidian's editor commands. Each returns one edit
/// that keeps every character outside the touched lines unchanged.
public enum MarkdownEditing {
    /// Makes every selected line a heading of `level`, replacing any heading marks it has.
    /// When every line already is a heading of that level, the headings are removed, as
    /// Obsidian's "Toggle heading" does. Blank lines between selected paragraphs stay blank.
    /// A quoted line keeps its `>` markers in front of the heading, so it stays in its quote
    /// or callout; a callout's own `[!type]` line stays as it is. The selection stays on the
    /// same text.
    public static func settingHeading(level: Int, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let clampedLevel = min(max(level, 1), 6)
        let lines = lineContents(in: text, range: lineRange(covering: selection, in: text))
        // A cursor on an empty line makes it a heading, but a blank line inside a selection
        // separates paragraphs and never becomes an empty heading.
        let skipsBlankLines = lines.count > 1
        func isSkipped(_ line: String) -> Bool {
            (skipsBlankLines && line.trimmingCharacters(in: .whitespaces).isEmpty) || MarkdownQuoteSyntax.isCalloutHeader(line)
        }
        func headingText(_ line: String) -> (start: Int, text: String) {
            let start = MarkdownListSyntax.listLine(line)?.quotePrefix.utf16.count ?? 0
            return (start, (line as NSString).substring(from: start))
        }
        let headingLines = lines.filter { line in !isSkipped(line.content) }
        let removes = !headingLines.isEmpty && headingLines.allSatisfy { line in
            MarkdownHeadingSyntax.level(of: headingText(line.content).text) == clampedLevel
        }
        let marker = removes ? "" : String(repeating: "#", count: clampedLevel) + " "
        return transformingLines(in: text, selection: selection) { line in
            guard !isSkipped(line) else { return nil }
            let (start, body) = headingText(line)
            return LineChange(range: NSRange(location: start, length: MarkdownHeadingSyntax.markerLengthKeepingListIndentation(of: body)), replacement: marker)
        }
    }

    // MARK: Lists

    /// Return in a list, a task list, or a quote, as Obsidian's smart lists do: the next
    /// line gets the same markup (the next number, an open checkbox), and the numbered
    /// items that follow are renumbered. On an empty item the markup is removed instead, or
    /// the item moves out one level when it is nested. Nil when Return should just insert
    /// a line break, as it does in code blocks, math blocks and frontmatter, where markup is text.
    ///
    /// `tabSize` is how many spaces one level is when the vault indents with tabs.
    public static func continuingList(in text: NSString, selection: NSRange, indentUnit: String, tabSize: Int = 4) -> MarkdownTextEdit? {
        guard selection.location <= text.length else { return nil }
        var lineStart = 0, lineEnd = 0, contentsEnd = 0
        text.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: selection.location, length: 0))
        let line = text.substring(with: NSRange(location: lineStart, length: contentsEnd - lineStart))
        guard let listLine = MarkdownListSyntax.listLine(line), NSMaxRange(selection) <= contentsEnd else { return nil }
        // A marker with nothing after it, such as a `-` just typed, is not continued: Return
        // there is an ordinary line break until a space follows the marker.
        guard !listLine.isListItem || !listLine.spacing.isEmpty else { return nil }
        let cursorInLine = selection.location - lineStart
        guard cursorInLine >= listLine.prefixLength else { return nil }
        guard !isInCodeOrFrontmatter(lineStart: lineStart, in: text),
              MarkdownStyleScanner.blockContext(atLineContaining: lineStart, in: text) != .mathBlock else { return nil }
        let itemText = (line as NSString).substring(from: min(listLine.prefixLength, (line as NSString).length))
        let isEmptyItem = itemText.trimmingCharacters(in: .whitespaces).isEmpty && NSMaxRange(selection) == contentsEnd
        if isEmptyItem {
            let lineContentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            if listLine.isListItem, !listLine.indentation.isEmpty {
                let outdentedIndentation = removingOneLevel(from: listLine.indentation, indentUnit: indentUnit, tabSize: tabSize)
                var marker = listLine.marker
                var itemAbove: MarkdownListSyntax.ListLine?
                // A numbered item that moves out continues the numbering of the level it joins.
                if listLine.orderedNumber != nil, let delimiter = listLine.marker.last,
                   let parentNumber = orderedNumber(ofItemAbove: lineStart, quotePrefix: listLine.quotePrefix,
                                                    indentationWidth: indentationWidth(outdentedIndentation, tabSize: tabSize), in: text, tabSize: tabSize) {
                    marker = String(parentNumber + 1) + String(delimiter)
                    itemAbove = MarkdownListSyntax.ListLine(quotePrefix: listLine.quotePrefix, indentation: outdentedIndentation,
                                                            marker: String(parentNumber) + String(delimiter), spacing: listLine.spacing,
                                                            taskStatus: nil, checkbox: "")
                }
                let outdented = listLine.quotePrefix + outdentedIndentation + marker + listLine.spacing
                    + (listLine.taskStatus.map { _ in "[ ] " } ?? "")
                let selectionAfter = NSRange(location: lineStart + outdented.utf16.count, length: 0)
                // The items that follow at the level the item joins count on after it.
                guard let itemAbove, let renumbering = renumberingItems(after: lineEnd, following: itemAbove, in: text, tabSize: tabSize) else {
                    return MarkdownTextEdit(range: lineContentRange, replacement: outdented, selectionAfter: selectionAfter)
                }
                let lineEnding = text.substring(with: NSRange(location: contentsEnd, length: lineEnd - contentsEnd))
                return MarkdownTextEdit(range: NSRange(location: lineStart, length: renumbering.end - lineStart),
                                        replacement: outdented + lineEnding + renumbering.replacement, selectionAfter: selectionAfter)
            }
            // A list item leaves its quote in place; a quote line alone ends the quote.
            let remaining = listLine.isListItem ? listLine.quotePrefix : ""
            return MarkdownTextEdit(range: lineContentRange, replacement: remaining, selectionAfter: NSRange(location: lineStart + remaining.utf16.count, length: 0))
        }
        // Past nine digits a number is no list marker, so the list ends there instead of
        // going on with an item that would not be one.
        if let number = listLine.orderedNumber, number >= 999_999_999 { return nil }
        let lineBreak = lineBreakForNewLine(lineStart: lineStart, lineEnd: lineEnd, contentsEnd: contentsEnd, in: text)
        if selection.length == 0, selection.location == contentsEnd,
           let firstChild = continuingAsFirstChild(of: listLine, lineEnd: lineEnd, contentsEnd: contentsEnd, lineBreak: lineBreak,
                                                   in: text, tabSize: tabSize) {
            return firstChild
        }
        var nextMarker = listLine.marker
        if let number = listLine.orderedNumber, let delimiter = listLine.marker.last { nextMarker = String(number + 1) + String(delimiter) }
        let continuation = lineBreak + listLine.quotePrefix + listLine.indentation + nextMarker + listLine.spacing + (listLine.taskStatus.map { _ in "[ ] " } ?? "")
        let selectionAfter = NSRange(location: selection.location + continuation.utf16.count, length: 0)
        // As in Obsidian, the spaces after the cursor go, so the new item's text follows its marker.
        var restStart = NSMaxRange(selection)
        while restStart < contentsEnd, [0x20, 0x09].contains(text.character(at: restStart)) { restStart += 1 }
        let replacedRange = NSRange(location: selection.location, length: restStart - selection.location)
        guard let renumbering = renumberingItems(after: lineEnd, following: listLine, in: text, tabSize: tabSize) else {
            return MarkdownTextEdit(range: replacedRange, replacement: continuation, selectionAfter: selectionAfter)
        }
        // One edit reaches from the cursor to the last renumbered item, so the new item and
        // the renumbering undo together.
        let restOfLine = text.substring(with: NSRange(location: restStart, length: lineEnd - restStart))
        return MarkdownTextEdit(range: NSRange(location: selection.location, length: renumbering.end - selection.location),
                                replacement: continuation + restOfLine + renumbering.replacement, selectionAfter: selectionAfter)
    }

    /// The line break a new line after this one gets: the line's own, or the one the line
    /// above has when this is the note's last line, so a CRLF note stays CRLF.
    static func lineBreakForNewLine(lineStart: Int, lineEnd: Int, contentsEnd: Int, in text: NSString) -> String {
        var ending = text.substring(with: NSRange(location: contentsEnd, length: lineEnd - contentsEnd))
        if ending.isEmpty, lineStart > 0 {
            let previousLine = lineContents(in: text, range: text.lineRange(for: NSRange(location: lineStart - 1, length: 0)))
            ending = previousLine.first?.ending ?? ""
        }
        // Unicode line and paragraph separators end a line for NSString, but a new list item
        // is a Markdown line, so it gets an ordinary line break.
        return ending == "\r\n" || ending == "\r" ? ending : "\n"
    }

    /// `lineBreakForNewLine` for the line `location` is in.
    static func lineBreakForNewLine(at location: Int, in text: NSString) -> String {
        var lineStart = 0, lineEnd = 0, contentsEnd = 0
        text.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
        return lineBreakForNewLine(lineStart: lineStart, lineEnd: lineEnd, contentsEnd: contentsEnd, in: text)
    }

    /// Whether the line at `lineStart` is inside fenced code or the note's frontmatter. A fence
    /// written in a quote or callout (`> ```) is code as the editor styles it: it runs to its
    /// closing fence or to the first line outside the quote, whichever comes first. A fence
    /// opens within the indentation limit of its list item, as the editor styles it.
    static func isInCodeOrFrontmatter(lineStart: Int, in text: NSString) -> Bool {
        codeQuoteDepth(lineStart: lineStart, in: text) != nil
    }

    /// How many quote markers the fenced code holding the line at `lineStart` is inside of
    /// (0 for code outside quotes and for the frontmatter), or nil when the line is not code,
    /// as `isInCodeOrFrontmatter(lineStart:in:)` reads it.
    static func codeQuoteDepth(lineStart: Int, in text: NSString) -> Int? {
        var location = 0
        if let frontmatterEnd = frontmatterEnd(in: text) {
            if lineStart < frontmatterEnd { return 0 }
            location = frontmatterEnd
        }
        var openFence: String?
        var fenceQuoteDepth = 0
        var fenceContainerColumn = 0
        let quoteMarker = unichar(UInt8(ascii: ">"))
        let listMarkerStarts = Set("-*+0123456789".utf16)
        while location < lineStart {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            defer { location = lineEnd }
            // Only a line starting with a fence character, a quote marker or a list marker can open or close a
            // fence, and a line outside the quote ends a quoted one, so the others are skipped
            // without making a string of each line.
            guard let firstCharacter = firstNonWhitespaceUnit(from: location, to: contentsEnd, in: text) else {
                if openFence != nil, fenceQuoteDepth > 0 { openFence = nil }
                continue
            }
            let canTouchFence = firstCharacter == unichar(UInt8(ascii: "`")) || firstCharacter == unichar(UInt8(ascii: "~")) || firstCharacter == quoteMarker
                || (openFence == nil && listMarkerStarts.contains(firstCharacter))
            guard canTouchFence || (openFence != nil && fenceQuoteDepth > 0) else { continue }
            let line = text.substring(with: NSRange(location: location, length: contentsEnd - location))
            if let fence = openFence {
                if MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: fenceQuoteDepth).depth >= fenceQuoteDepth {
                    if MarkdownFenceSyntax.closes(fence, untrimmedLine: line, quoteDepth: fenceQuoteDepth,
                                                  containerColumn: fenceContainerColumn) { openFence = nil }
                    continue
                }
                openFence = nil
            }
            let (depth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: .max)
            if let (fence, _) = MarkdownFenceSyntax.opening(content) ?? MarkdownFenceSyntax.openingAfterListMarker(content),
               ListItemContainers.allowsFence(on: line, startingAt: location, quoteDepth: depth, in: text) {
                openFence = fence
                fenceQuoteDepth = depth
                fenceContainerColumn = MarkdownFenceSyntax.containerColumn(ofFenceOn: line, startingAt: location, quoteDepth: depth, in: text)
            }
        }
        guard openFence != nil else { return nil }
        guard fenceQuoteDepth > 0 else { return 0 }
        // The line itself is outside a quoted fence when it has fewer quote markers than the fence.
        var lineContentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &lineContentsEnd, for: NSRange(location: lineStart, length: 0))
        let line = text.substring(with: NSRange(location: lineStart, length: lineContentsEnd - lineStart))
        return MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: fenceQuoteDepth).depth >= fenceQuoteDepth ? fenceQuoteDepth : nil
    }

    /// Where the note's frontmatter ends, just past its closing line, or nil when the note
    /// has none. A `---` first line without a closing line is a thematic break. Read as
    /// the rest of the app reads it: lines are not trimmed, so an indented `  ---` in a
    /// block scalar does not close it, and `--- ` with spaces after it is not an opening line.
    static func frontmatterEnd(in text: NSString) -> Int? {
        let length = FrontmatterLocator.length(in: text)
        return length > 0 ? length : nil
    }

    private static func firstNonWhitespaceUnit(from start: Int, to end: Int, in text: NSString) -> unichar? {
        var location = start
        while location < end {
            let unit = text.character(at: location)
            if unit != 32 && unit != 9 { return unit }
            location += 1
        }
        return nil
    }

    /// How wide `indentation` is in columns, with a tab as wide as `tabSize` spaces.
    static func indentationWidth(_ indentation: String, tabSize: Int) -> Int {
        indentation.utf16.reduce(0) { width, unit in width + (unit == 9 ? max(tabSize, 1) : 1) }
    }

    /// Whether the line has no text, only spaces or the markers of a quote as deep as `quoteDepth` (of any quote for nil):
    /// a `>` between the items of a callout's list ends the list no more than a blank line does elsewhere.
    static func isBlankLine(_ line: String, inQuoteOfDepth quoteDepth: Int?) -> Bool {
        if line.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        guard line.allSatisfy({ character in character == ">" || character == " " || character == "\t" }) else { return false }
        return quoteDepth == nil || line.filter { character in character == ">" }.count == quoteDepth
    }

    /// Whether `line`, a line of a quote or callout, stands in a list item indented by `itemWidth` after `quotePrefix`: its
    /// first quote mark there is further in.
    static func isInItem(_ line: String, indentedBy itemWidth: Int, quotePrefix: String, tabSize: Int) -> Bool {
        guard line.hasPrefix(quotePrefix) else { return false }
        return indentationWidth(String(line.dropFirst(quotePrefix.count).prefix { character in character == " " || character == "\t" }), tabSize: tabSize) > itemWidth
    }

    /// The number of the closest numbered item above `lineStart` at `indentationWidth`, or
    /// nil when the item there is a bullet or the list ends first.
    static func orderedNumber(ofItemAbove lineStart: Int, quotePrefix: String, indentationWidth targetWidth: Int,
                                      in text: NSString, tabSize: Int) -> Int? {
        let quoteDepth = quotePrefix.filter { character in character == ">" }.count
        var location = lineStart
        while location > 0 {
            let previousRange = text.lineRange(for: NSRange(location: location - 1, length: 0))
            location = previousRange.location
            guard let previousLine = lineContents(in: text, range: previousRange).first?.content,
                  !isBlankLine(previousLine, inQuoteOfDepth: quoteDepth) else { continue }
            let parsed = MarkdownListSyntax.listLine(previousLine)
            guard (parsed?.quotePrefix ?? "").filter({ character in character == ">" }).count == quoteDepth else {
                if isInItem(previousLine, indentedBy: targetWidth, quotePrefix: quotePrefix, tabSize: tabSize) { continue }
                return nil
            }
            guard let parsed, parsed.isListItem else {
                // Text indented past the level belongs to an item above; anything else ends the list.
                let leadingWhitespace = String(previousLine.dropFirst(parsed?.quotePrefix.count ?? 0).prefix { character in character == " " || character == "\t" })
                if indentationWidth(leadingWhitespace, tabSize: tabSize) > targetWidth { continue }
                return nil
            }
            let width = indentationWidth(parsed.indentation, tabSize: tabSize)
            if width > targetWidth { continue }
            return width == targetWidth ? parsed.orderedNumber : nil
        }
        return nil
    }

    /// After Return adds item n + 1, the numbered items that follow in the same list are
    /// renumbered while they count up one by one, as Obsidian's smart lists do. Numbering
    /// that is not sequential, such as every item written `1.`, is left alone. Returns the
    /// new text from `start` to `end`, or nil when nothing changes.
    private static func renumberingItems(after start: Int, following item: MarkdownListSyntax.ListLine, in text: NSString,
                                         tabSize: Int) -> (end: Int, replacement: String)? {
        guard var previousNumber = item.orderedNumber, let delimiter = item.marker.last else { return nil }
        let targetWidth = indentationWidth(item.indentation, tabSize: tabSize)
        let quoteDepth = item.quotePrefix.filter { character in character == ">" }.count
        var replacement = "", unchangedSinceLastItem = ""
        var end: Int?
        var location = start
        while location < text.length {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let line = text.substring(with: NSRange(location: location, length: contentsEnd - location))
            let wholeLine = text.substring(with: NSRange(location: location, length: lineEnd - location))
            defer { location = lineEnd }
            if isBlankLine(line, inQuoteOfDepth: quoteDepth) { unchangedSinceLastItem += wholeLine; continue }
            let parsed = MarkdownListSyntax.listLine(line)
            guard (parsed?.quotePrefix ?? "").filter({ character in character == ">" }).count == quoteDepth else {
                guard isInItem(line, indentedBy: targetWidth, quotePrefix: item.quotePrefix, tabSize: tabSize) else { break }
                unchangedSinceLastItem += wholeLine
                continue
            }
            guard let parsed, parsed.isListItem else {
                // A continuation line of an item stays in the list; a paragraph ends it.
                let leadingWhitespace = String(line.dropFirst(parsed?.quotePrefix.count ?? 0).prefix { character in character == " " || character == "\t" })
                guard indentationWidth(leadingWhitespace, tabSize: tabSize) > targetWidth else { break }
                unchangedSinceLastItem += wholeLine
                continue
            }
            let width = indentationWidth(parsed.indentation, tabSize: tabSize)
            if width > targetWidth { unchangedSinceLastItem += wholeLine; continue }
            guard width == targetWidth, let number = parsed.orderedNumber, parsed.marker.last == delimiter, number == previousNumber + 1 else { break }
            let markerStart = (parsed.quotePrefix + parsed.indentation).utf16.count
            let renumberedLine = (wholeLine as NSString).replacingCharacters(in: NSRange(location: markerStart, length: parsed.marker.utf16.count),
                                                                             with: String(number + 1) + String(delimiter))
            replacement += unchangedSinceLastItem + renumberedLine
            unchangedSinceLastItem = ""
            end = lineEnd
            previousNumber = number
        }
        return end.map { end in (end, replacement) }
    }

    /// Moves the selected lines one level in (Tab), keeping the selection on the same text.
    /// The lines nested under a selected list item move with it, as Obsidian moves an item's
    /// children: Tab on a parent keeps its children under it.
    public static func indenting(in text: NSString, selection: NSRange, indentUnit: String, tabSize: Int = 4) -> MarkdownTextEdit {
        let isInProperties = isInProperties(selection.location, of: text)
        let indentUnit = isInProperties ? propertyIndentUnit : indentUnit
        let edit = transformingLines(in: text, selection: selection, through: endOfNestedLines(under: selection, in: text, tabSize: tabSize)) { line in
            guard !line.isEmpty, !isInProperties || !isPropertyBoundary(line) else { return nil }
            let quotePrefixLength = MarkdownListSyntax.listLine(line)?.quotePrefix.utf16.count ?? 0
            // After the tabs the line begins with: in front of one, two spaces would not move the line.
            let tabCount = (line as NSString).substring(from: quotePrefixLength).prefix { character in character == "\t" }.count
            return LineChange(range: NSRange(location: quotePrefixLength + tabCount, length: 0), replacement: indentUnit)
        }
        return renumberingLists(after: edit, in: text, tabSize: tabSize, movesItemsWithTheirText: true)
    }

    /// Moves the selected lines one level out (Shift-Tab), with the lines nested under the last
    /// selected list item when that item moves out. `tabSize` is how many spaces one level is
    /// when the vault indents with tabs.
    public static func outdenting(in text: NSString, selection: NSRange, indentUnit: String, tabSize: Int = 4) -> MarkdownTextEdit {
        let indentUnit = isInProperties(selection.location, of: text) ? propertyIndentUnit : indentUnit
        let nestedLinesEnd = endOfNestedLines(under: selection, in: text, tabSize: tabSize, onlyWhenIndented: true)
        let edit = transformingLines(in: text, selection: selection, through: nestedLinesEnd) { line in
            let quotePrefixLength = MarkdownListSyntax.listLine(line)?.quotePrefix.utf16.count ?? 0
            let whitespaceEnd = leadingWhitespaceEnd(in: line, after: quotePrefixLength)
            let leadingWhitespace = (line as NSString).substring(with: NSRange(location: quotePrefixLength, length: whitespaceEnd - quotePrefixLength))
            let remainingLength = removingOneLevel(from: leadingWhitespace, indentUnit: indentUnit, tabSize: tabSize).utf16.count
            guard remainingLength < leadingWhitespace.utf16.count else { return nil }
            return LineChange(range: NSRange(location: quotePrefixLength + remainingLength, length: leadingWhitespace.utf16.count - remainingLength), replacement: "")
        }
        return renumberingLists(after: edit, in: text, tabSize: tabSize, movesItemsWithTheirText: true)
    }

    /// Where the lines nested under the list item on the last line `selection` touches end:
    /// its child items and continuation lines, each more indented than the item and in the
    /// same quote, up to the first blank or less indented line. The selection's own lines'
    /// end when that line is no list item or has nothing under it, and, with
    /// `onlyWhenIndented`, when the item has no indentation to give up.
    static func endOfNestedLines(under selection: NSRange, in text: NSString, tabSize: Int, onlyWhenIndented: Bool = false) -> Int {
        let linesRange = lineRange(covering: selection, in: text)
        let lastLineRange = text.lineRange(for: NSRange(location: max(NSMaxRange(linesRange) - 1, linesRange.location), length: 0))
        guard let lastLine = lineContents(in: text, range: lastLineRange).first,
              let item = MarkdownListSyntax.listLine(lastLine.content), item.isListItem,
              !onlyWhenIndented || !item.indentation.isEmpty else { return NSMaxRange(linesRange) }
        let itemWidth = indentationWidth(item.indentation, tabSize: tabSize)
        var end = NSMaxRange(linesRange)
        while end < text.length {
            let nextLineRange = text.lineRange(for: NSRange(location: end, length: 0))
            guard let nextLine = lineContents(in: text, range: nextLineRange).first, nextLine.content.hasPrefix(item.quotePrefix) else { break }
            let afterQuote = String(nextLine.content.dropFirst(item.quotePrefix.count))
            let indentation = String(afterQuote.prefix { character in character == " " || character == "\t" })
            guard indentation.count < afterQuote.count, indentationWidth(indentation, tabSize: tabSize) > itemWidth else { break }
            end = NSMaxRange(nextLineRange)
        }
        return end
    }

    /// `indentation` is spaces and tabs only, so its Characters and UTF-16 units agree.
    private static func removingOneLevel(from indentation: String, indentUnit: String, tabSize: Int) -> String {
        if indentation.hasSuffix("\t") { return String(indentation.dropLast()) }
        // In a vault that indents with tabs, a level written in spaces is one tab wide.
        let spaceCount = max(indentUnit == "\t" ? tabSize : indentUnit.count, 1)
        let trailingSpaces = indentation.reversed().prefix { character in character == " " }.count
        return String(indentation.dropLast(min(trailingSpaces, spaceCount)))
    }

    /// Obsidian's "Toggle checkbox status" (⌘L): plain text becomes a task, a list item
    /// gets a checkbox, and a task is checked or unchecked.
    public static func togglingTask(in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let lines = lineContents(in: text, range: lineRange(covering: selection, in: text))
        let makesDone = lines.contains { line in MarkdownListSyntax.listLine(line.content)?.taskStatus == " " }
        return transformingLines(in: text, selection: selection) { line in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty || lines.count == 1 else { return nil }
            let parsed = MarkdownListSyntax.listLine(line)
            if let parsed, let status = parsed.taskStatus {
                let newStatus = makesDone ? "x" : (status == " " ? "x" : " ")
                let statusOffset = (parsed.quotePrefix + parsed.indentation + parsed.marker + parsed.spacing).utf16.count + 1
                // A custom status can be an emoji, two UTF-16 units wide.
                return LineChange(range: NSRange(location: statusOffset, length: String(status).utf16.count), replacement: newStatus)
            }
            if let parsed, parsed.isListItem {
                let insertionOffset = (parsed.quotePrefix + parsed.indentation + parsed.marker + parsed.spacing).utf16.count
                // A marker that ends the line has no space after it yet.
                return LineChange(range: NSRange(location: insertionOffset, length: 0), replacement: parsed.spacing.isEmpty ? " [ ] " : "[ ] ")
            }
            let insertionOffset = leadingWhitespaceEnd(in: line, after: parsed?.quotePrefix.utf16.count ?? 0)
            return LineChange(range: NSRange(location: insertionOffset, length: 0), replacement: "- [ ] ")
        }
    }

    /// Turns the selected lines into a bulleted or numbered list, or back into plain text
    /// when they already are one.
    public static func togglingList(numbered: Bool, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let lines = lineContents(in: text, range: lineRange(covering: selection, in: text))
        let nonEmptyLines = lines.filter { line in !line.content.trimmingCharacters(in: .whitespaces).isEmpty }
        let removes = !nonEmptyLines.isEmpty && nonEmptyLines.allSatisfy { line in
            guard let parsed = MarkdownListSyntax.listLine(line.content), parsed.isListItem else { return false }
            return (parsed.orderedNumber != nil) == numbered
        }
        var numbers = NestedListNumbers()
        return transformingLines(in: text, selection: selection) { line in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty || lines.count == 1 else { return nil }
            let parsed = MarkdownListSyntax.listLine(line)
            let quoteLength = parsed?.quotePrefix.utf16.count ?? 0
            let markerStart = leadingWhitespaceEnd(in: line, after: quoteLength)
            let markerLength = parsed.map { parsed in parsed.isListItem ? (parsed.marker + parsed.spacing).utf16.count : 0 } ?? 0
            let markerRange = NSRange(location: markerStart, length: markerLength)
            if removes { return LineChange(range: markerRange, replacement: "") }
            guard numbered else { return LineChange(range: markerRange, replacement: "- ") }
            let indentation = (line as NSString).substring(with: NSRange(location: quoteLength, length: markerStart - quoteLength))
            let number = numbers.next(quotePrefix: parsed?.quotePrefix ?? "", width: indentationWidth(indentation, tabSize: 4))
            return LineChange(range: markerRange, replacement: "\(number). ")
        }
    }

    /// The numbers of a list being made: each level counts on its own, and a level nested under a new item starts again.
    private struct NestedListNumbers {
        private var quotePrefix = ""
        /// The levels open at the last line, the outermost first.
        private var levels: [(width: Int, number: Int)] = []

        mutating func next(quotePrefix: String, width: Int) -> Int {
            if quotePrefix != self.quotePrefix { levels = [] }
            self.quotePrefix = quotePrefix
            while let last = levels.last, last.width > width { levels.removeLast() }
            if levels.last?.width == width { levels[levels.count - 1].number += 1 } else { levels.append((width, 1)) }
            return levels[levels.count - 1].number
        }
    }

    /// The UTF-16 offset in `line` just past the spaces and tabs that start at `start`.
    private static func leadingWhitespaceEnd(in line: String, after start: Int) -> Int {
        let lineText = line as NSString
        var location = min(start, lineText.length)
        while location < lineText.length, lineText.character(at: location) == 32 || lineText.character(at: location) == 9 { location += 1 }
        return location
    }

    /// Obsidian's "Move line up" and "Move line down": the selected lines swap with the
    /// line above or below. Nil at the start or end of the note. Line breaks are measured
    /// as NSString finds them (CRLF, LF, CR and the Unicode separators), so when the note's
    /// last line takes part, the line break moves with the lines and each keeps its kind.
    ///
    /// `foldedSections` are the whole lines of the sections folded away. A folded section
    /// moves and is moved past as one unit, as in Obsidian: a line that swapped with its
    /// header alone would land in the part that is hidden and seem to vanish.
    /// Numbered lists the lines move in are counted again, as Obsidian's smart lists do.
    public static func movingLines(up: Bool, in text: NSString, selection: NSRange, foldedSections: [NSRange] = []) -> MarkdownTextEdit? {
        movingLinesAsWritten(up: up, in: text, selection: selection, foldedSections: foldedSections)
            .map { edit in renumberingLists(after: edit, in: text, tabSize: 4) }
    }

    private static func movingLinesAsWritten(up: Bool, in text: NSString, selection: NSRange, foldedSections: [NSRange]) -> MarkdownTextEdit? {
        func wholeUnit(_ lines: NSRange) -> NSRange {
            foldedSections.reduce(lines) { unit, section in
                NSIntersectionRange(section, unit).length > 0 && NSMaxRange(section) <= text.length ? NSUnionRange(unit, section) : unit
            }
        }
        func contentAndEnding(_ range: NSRange) -> (content: String, ending: String) {
            let ending = lineContents(in: text, range: range).last?.ending ?? ""
            return (text.substring(with: NSRange(location: range.location, length: range.length - ending.utf16.count)), ending)
        }
        let blockRange = wholeUnit(lineRange(covering: selection, in: text))
        let block = text.substring(with: blockRange)
        let (blockContent, blockEnding) = contentAndEnding(blockRange)
        if up {
            guard blockRange.location > 0 else { return nil }
            let previousRange = wholeUnit(text.lineRange(for: NSRange(location: blockRange.location - 1, length: 0)))
            let previous = contentAndEnding(previousRange)
            // The note's last line has no line break: it takes the one the line above had.
            let replacement = blockEnding.isEmpty ? block + previous.ending + previous.content : block + previous.content + previous.ending
            let combined = NSRange(location: previousRange.location, length: NSMaxRange(blockRange) - previousRange.location)
            return MarkdownTextEdit(range: combined, replacement: replacement,
                                    selectionAfter: NSRange(location: selection.location - previousRange.length, length: selection.length))
        }
        // After the note's last line break there is one more line, an empty one.
        guard NSMaxRange(blockRange) < text.length || !blockEnding.isEmpty else { return nil }
        let nextRange = wholeUnit(text.lineRange(for: NSRange(location: NSMaxRange(blockRange), length: 0)))
        let next = contentAndEnding(nextRange)
        // When the line below is the note's last, the block's line break goes between them
        // and the block becomes the last line, so a selection that took in that break ends
        // at the block's text instead.
        let movedLine = next.ending.isEmpty ? next.content + blockEnding : next.content + next.ending
        let movedBlock = next.ending.isEmpty ? blockContent : block
        let replacement = movedLine + movedBlock
        let blockEnd = blockRange.location + replacement.utf16.count
        // A position between the CR and LF of a moved line break has no place in the block.
        let location = min(selection.location + movedLine.utf16.count, blockEnd)
        let combined = NSRange(location: blockRange.location, length: NSMaxRange(nextRange) - blockRange.location)
        return MarkdownTextEdit(range: combined, replacement: replacement,
                                selectionAfter: NSRange(location: location, length: max(0, min(selection.length, blockEnd - location))))
    }

    // MARK: Inline markup

    /// Bold, italic, highlight and the like: wraps the selection, or the word at the cursor,
    /// in `marker`, or removes the marker when it is already there. With nothing to wrap,
    /// the markers are inserted with the cursor between them.
    public static func togglingWrap(_ marker: String, closingMarker: String? = nil, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let closing = closingMarker ?? marker
        let openingLength = marker.utf16.count
        // Markdown's inline markup ends with its paragraph, so over several lines each line's text gets its own.
        if selection.length > 0, closing == marker, let lineByLine = togglingWrapLineByLine(marker, in: text, selection: selection) { return lineByLine }
        if marker == "%%", closing == marker, let comment = togglingComment(of: selection, in: text) { return comment }
        let selection = closing == marker
            ? selectionTakingCutElements(marker, in: text, selection: selectionTakingMarkup(marker, in: text, selection: selection)) : selection
        // The cursor inside a phrase in this markup, `**hello wo|rld**`, takes the markup off
        // the whole phrase, not only the word under the cursor.
        if selection.length == 0, closing == marker, let unwrapped = removingEnclosingMarkup(marker, around: selection, in: text) { return unwrapped }
        // A coloured highlight's opening is `==` and its emoji (`==🔴text==`), which the markers' runs below do not see; nor do
        // they see a highlight from a part of its text, where they would write markers inside it.
        if marker == "==", closing == marker, let unwrapped = HighlightColorEditing.removingHighlight(around: selection, in: text) { return unwrapped }
        if closing == marker, let edit = removingMarkersRightOutside(marker, selection: selection, in: text)
            ?? joiningMarkupCutByTheSelection(marker, in: text, selection: selection) { return edit }
        var range = selection
        if range.length == 0, let word = wordRange(at: range.location, in: text) {
            // Around a word of a link's address or of code, the markers would take the link apart or show.
            range = closing == marker ? selectionTakingCutElements(marker == "%%" ? "~={" : marker, in: text, selection: word) : word
        }
        let selectedText = text.substring(with: range)
        if let markerUnit = repeatedUnit(of: marker), closing == marker {
            if let unwrapped = removingRepeatedMarker(markerUnit, length: openingLength, around: range, selection: selection, in: text) { return unwrapped }
        } else if let unwrapped = removingMarkersThatDiffer(marker, closing, around: range, selection: selection, in: text) {
            return unwrapped
        }
        // A part of a phrase in this markup takes it off the whole phrase, as the cursor in it does: markers written inside
        // the phrase, `**one **two****`, would show, and one more pair at each press.
        if selection.length > 0, closing == marker, let unwrapped = removingEnclosingMarkup(marker, around: selection, in: text) { return unwrapped }
        if marker == "%%", closing == marker, let comment = commentAroundBlocks(of: selection, in: text) { return comment }
        // Spans of this markup inside the selection join the one made, so `**a** and **b**`
        // becomes one span instead of having its outer markers taken for one pair. A marker that stands alone is text.
        var wrappedText = selectedText
        if closing == marker {
            if selection.length > 0 { range = rangeTakingLoneMarkersBeside(range, marker: marker, in: text) }
            // A coloured highlight's emoji goes with its markers.
            let joinedMarkers = openingLength >= 2 ? markersOfPhrases(marker, in: range, of: text) : []
            wrappedText = phraseContent(of: range, without: joinedMarkers, opening: marker, marker: marker, in: text)
        }
        let wrapped = marker + wrappedText + closing
        if closing == marker, let unchanged = leavingMarkersAlone(wrappedText, between: marker, at: range, selection: selection, in: text) { return unchanged }
        if wrappedText != selectedText {
            return MarkdownTextEdit(range: range, replacement: wrapped, selectionAfter: NSRange(location: range.location + openingLength, length: wrappedText.utf16.count))
        }
        let cursorAfter = selection.length == 0 && range.length == 0
            ? NSRange(location: range.location + openingLength, length: 0)
            : NSRange(location: selection.location + openingLength, length: selection.length)
        return MarkdownTextEdit(range: range, replacement: wrapped, selectionAfter: cursorAfter)
    }

    /// Removes the markers of the span written with `marker` around the cursor, or holding the whole selection, on its line.
    private static func removingEnclosingMarkup(_ marker: String, around selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        let location = selection.location
        guard NSMaxRange(selection) <= text.length else { return nil }
        func isInside(_ whole: NSRange) -> Bool {
            guard selection.length > 0 else { return location > whole.location && location < NSMaxRange(whole) }
            return location >= whole.location && NSMaxRange(selection) <= NSMaxRange(whole)
        }
        let markerLength = marker.utf16.count
        if marker == "%%" {
            return ObsidianComments.commentRanges(inNoteText: text as String).first(where: isInside).map { comment in
                removingPhrase(comment, content: contentOfComment(comment, in: text), marker: marker, selection: selection, in: text)
            }
        }
        guard let style = delimitedStyle(of: marker) else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
        let enclosing = MarkdownStyleScanner.spans(in: text, range: lineRange).first { span in
            guard span.style == style, let whole = span.inlineElementRange, whole.length >= 2 * markerLength,
                  isInside(whole) else { return false }
            guard text.substring(with: NSRange(location: whole.location, length: markerLength)) == marker else { return false }
            // Code in two backticks and `$$` display math are written with other markers than the command's.
            let isCodeOrMath = style == .inlineCode || style == .math
            return !isCodeOrMath || text.character(at: whole.location + markerLength) != text.character(at: whole.location)
        }
        guard let enclosing, let whole = enclosing.inlineElementRange else { return nil }
        return removingMarkers(marker, from: whole, selection: selection, in: text)
    }

    /// The phrase at `whole` without its markers, the cursor or the selection kept on its text.
    private static func removingMarkers(_ marker: String, from whole: NSRange, selection: NSRange, in text: NSString) -> MarkdownTextEdit {
        let markerLength = marker.utf16.count
        let contentRange = NSRange(location: whole.location + markerLength, length: whole.length - 2 * markerLength)
        return removingPhrase(whole, content: contentRange, marker: marker, selection: selection, in: text)
    }

    /// The UTF-16 unit a marker such as `*`, `**` or `==` repeats, or nil for other markers.
    private static func repeatedUnit(of marker: String) -> unichar? {
        guard let firstUnit = marker.utf16.first, marker.utf16.allSatisfy({ unit in unit == firstUnit }) else { return nil }
        return firstUnit
    }

    /// Removes a marker made of one repeated character when it surrounds the text at
    /// `range`, or returns nil when it does not. The whole run of that character on each
    /// side decides: `*` is not around `**word**`, which is bold, but it is around
    /// `***word***`, where emphasis runs of three are italic inside bold.
    private static func removingRepeatedMarker(_ markerUnit: unichar, length markerLength: Int, around range: NSRange, selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        // The text inside the markers: the selection without marker characters at its edges.
        var contentStart = range.location, contentEnd = NSMaxRange(range)
        while contentStart < contentEnd, text.character(at: contentStart) == markerUnit { contentStart += 1 }
        while contentEnd > contentStart, text.character(at: contentEnd - 1) == markerUnit { contentEnd -= 1 }
        // A selection of marker characters alone, such as an empty `****`, is split in half.
        if range.length > 0, contentStart == contentEnd {
            contentStart = range.location + range.length / 2
            contentEnd = contentStart
        }
        var runStart = contentStart, runEnd = contentEnd
        while runStart > 0, text.character(at: runStart - 1) == markerUnit { runStart -= 1 }
        while runEnd < text.length, text.character(at: runEnd) == markerUnit { runEnd += 1 }
        let leftRun = contentStart - runStart, rightRun = runEnd - contentEnd
        let isEmphasis = markerUnit == 42 || markerUnit == 95  // `*` or `_`
        let isPresent = (leftRun == markerLength && rightRun == markerLength)
            || (isEmphasis && markerLength < 3 && leftRun == 3 && rightRun == 3)
        guard isPresent else { return nil }
        let contentRange = NSRange(location: contentStart, length: contentEnd - contentStart)
        guard let markerScalar = Unicode.Scalar(markerUnit), canBePhraseContent(contentRange, in: text), !isEscaped(runStart, in: text) else { return nil }
        let marker = String(repeating: Character(markerScalar), count: markerLength)
        // `**a** and **b**`: the outer markers belong to two spans, not one around the rest.
        if text.substring(with: contentRange).contains(marker),
           !isWholePhrase(marker, at: NSRange(location: runStart, length: runEnd - runStart), in: text) { return nil }
        return removingPhrase(NSRange(location: contentStart - markerLength, length: contentRange.length + 2 * markerLength), content: contentRange,
                              marker: marker, selection: selection.length == 0 ? selection : contentRange, in: text)
    }

    /// The character the UTF-16 unit at `index` belongs to, both halves of a surrogate pair
    /// giving the whole character: a letter such as 𠮷 or 𝐀 is two units, and each alone
    /// read as no letter, so a word containing one was cut short.
    static func scalar(containingUnitAt index: Int, in text: NSString) -> Unicode.Scalar? {
        guard index >= 0, index < text.length else { return nil }
        let unit = text.character(at: index)
        if UTF16.isLeadSurrogate(unit) {
            guard index + 1 < text.length, UTF16.isTrailSurrogate(text.character(at: index + 1)) else { return nil }
            return Unicode.Scalar(0x10000 + (UInt32(unit) - 0xD800) << 10 + (UInt32(text.character(at: index + 1)) - 0xDC00))
        }
        if UTF16.isTrailSurrogate(unit) {
            guard index > 0, UTF16.isLeadSurrogate(text.character(at: index - 1)) else { return nil }
            return scalar(containingUnitAt: index - 1, in: text)
        }
        return Unicode.Scalar(unit)
    }

    // MARK: Pairs

    /// Brackets and quotes typed in pairs, as Obsidian's "Auto pair brackets" does.
    public static let bracketPairs: [String: String] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'"]
    /// Markdown markers typed in pairs, as Obsidian's "Auto pair Markdown syntax" does with
    /// the backtick. Obsidian also pairs `*` and `_`; Graphite does not, since a bullet typed
    /// as `* ` would end with a stray `*` and `snake_case` would get a second underscore.
    public static let markdownPairs: [String: String] = ["`": "`"]
    /// Markdown markers that wrap a selection, as Obsidian's "Auto pair Markdown syntax" does;
    /// `%` typed twice makes an Obsidian comment.
    public static let markdownWrapMarkers: Set<String> = ["*", "_", "~", "=", "`", "$", "%"]

    /// The pairs typed with the two settings as they are.
    private static func typedPairs(pairsBrackets: Bool, pairsMarkdown: Bool) -> [String: String] {
        (pairsBrackets ? bracketPairs : [:]).merging(pairsMarkdown ? markdownPairs : [:]) { bracketClosing, _ in bracketClosing }
    }

    /// What typing `typed` should do instead of inserting it, or nil to insert it as usual.
    public static func pairing(typed: String, in text: NSString, selection: NSRange, pairsBrackets: Bool, pairsMarkdown: Bool) -> MarkdownTextEdit? {
        guard typed.utf16.count == 1 else { return nil }
        let pairs = typedPairs(pairsBrackets: pairsBrackets, pairsMarkdown: pairsMarkdown)
        let next = selection.length == 0 && selection.location < text.length ? text.substring(with: NSRange(location: selection.location, length: 1)) : ""
        let previous = selection.location > 0 ? text.substring(with: NSRange(location: selection.location - 1, length: 1)) : ""
        if selection.length > 0 {
            let wraps = pairs[typed] != nil || (pairsMarkdown && markdownWrapMarkers.contains(typed))
            guard wraps else { return nil }
            let closing = pairs[typed] ?? typed
            let selected = text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: typed + selected + closing,
                                    selectionAfter: NSRange(location: selection.location + 1, length: selection.length))
        }
        // Typing a closing character right in front of the same one steps over it.
        if Set(pairs.values).contains(typed), next == typed {
            return MarkdownTextEdit(range: NSRange(location: selection.location, length: 0), replacement: "",
                                    selectionAfter: NSRange(location: selection.location + 1, length: 0))
        }
        guard let closing = pairs[typed] else { return nil }
        let previousScalar = scalar(containingUnitAt: selection.location - 1, in: text)
        let nextScalar = selection.length == 0 ? scalar(containingUnitAt: selection.location, in: text) : nil
        // Quotes and backticks pair only at the start of a word, so "it's" and "l'été" stay as
        // typed and three backticks make a code fence.
        if typed == "\"" || typed == "'" || typed == "`" {
            if let previousScalar, CharacterSet.alphanumerics.contains(previousScalar) || previous == typed { return nil }
        }
        // In front of a word, an opening bracket is typed alone.
        if let nextScalar, CharacterSet.alphanumerics.contains(nextScalar) { return nil }
        return MarkdownTextEdit(range: selection, replacement: typed + closing, selectionAfter: NSRange(location: selection.location + 1, length: 0))
    }

    /// A web address pasted over selected text makes the text a link to it, as Obsidian
    /// does; nil when the pasted text is not one address or the selection is not one line.
    public static func linkingSelection(to pastedText: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return nil }
        let address = pastedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLinkableAddress(address) else { return nil }
        let selectedText = text.substring(with: selection)
        // Selected text that is itself an address is replaced as usual. Words such as
        // `Note: hello` are not one, though URL(string:) gives them a scheme of `Note`.
        guard selectedText.rangeOfCharacter(from: .newlines) == nil, !isLinkableAddress(selectedText) else { return nil }
        // A link means nothing in code or a property's value: there the address replaces the text, as a plain paste does.
        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        guard !isInCodeOrFrontmatter(lineStart: lineRange.location, in: text),
              !MarkdownCodeRanges.codeSpans(in: text, range: lineRange).contains(where: { codeSpan in
                  selection.length < codeSpan.range.length && NSUnionRange(codeSpan.range, selection) == codeSpan.range
              }) else { return nil }
        let label = selectedText.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        let destination = address.contains("(") || address.contains(")") ? "<\(address)>" : address
        let replacement = "[\(label)](\(destination))"
        return MarkdownTextEdit(range: selection, replacement: replacement, selectionAfter: NSRange(location: selection.location + (replacement as NSString).length, length: 0))
    }

    /// One address, with no spaces, in a scheme a pasted link can have.
    private static func isLinkableAddress(_ text: String) -> Bool {
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let scheme = URL(string: text)?.scheme?.lowercased() else { return false }
        return ["http", "https", "mailto", "obsidian"].contains(scheme)
    }

    /// What typing or pasting `typed` does at the very end of a note whose last line closes
    /// its properties: the text goes on a new line below them. On the closing line it would
    /// make `---H`, which closes nothing, and the properties would become text. Nil elsewhere,
    /// and for spaces, which the closing line may end with.
    public static func typingBelowClosingProperties(typed: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard selection.length == 0, selection.location == text.length, text.length > 0, !typed.isEmpty,
              typed.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted) != nil,
              let firstCharacter = typed.utf16.first, !isLineBreakUnit(firstCharacter),
              !isLineBreakUnit(text.character(at: text.length - 1)), FrontmatterLocator.length(in: text) == text.length else { return nil }
        let replacement = lineBreakForNewLine(lineStart: text.lineRange(for: NSRange(location: text.length, length: 0)).location,
                                              lineEnd: text.length, contentsEnd: text.length, in: text) + typed
        return MarkdownTextEdit(range: selection, replacement: replacement, selectionAfter: NSRange(location: text.length + replacement.utf16.count, length: 0))
    }

    /// Backspace between an empty pair, such as `(|)` or `[[|]]`, removes both halves.
    public static func deletingPair(in text: NSString, selection: NSRange, pairsBrackets: Bool = true, pairsMarkdown: Bool = true) -> MarkdownTextEdit? {
        guard selection.length == 0, selection.location > 0, selection.location < text.length else { return nil }
        let previous = text.substring(with: NSRange(location: selection.location - 1, length: 1))
        let next = text.substring(with: NSRange(location: selection.location, length: 1))
        guard typedPairs(pairsBrackets: pairsBrackets, pairsMarkdown: pairsMarkdown)[previous] == next else { return nil }
        return MarkdownTextEdit(range: NSRange(location: selection.location - 1, length: 2), replacement: "", selectionAfter: NSRange(location: selection.location - 1, length: 0))
    }

    // MARK: Line transforms

    /// One replacement inside a line, in UTF-16 offsets of the line without its line ending.
    private struct LineChange {
        let range: NSRange
        let replacement: String
    }

    /// Applies `change` to each line the selection touches; nil leaves a line as it is. The
    /// selection stays on the same text: a position before the changed part of its line
    /// does not move, one after it moves with the text, and one inside replaced markup goes
    /// to the end of the new markup.
    private static func transformingLines(in text: NSString, selection: NSRange, through linesEnd: Int? = nil,
                                          _ change: (String) -> LineChange?) -> MarkdownTextEdit {
        let selectedLines = lineRange(covering: selection, in: text)
        let linesRange = NSRange(location: selectedLines.location, length: max(NSMaxRange(selectedLines), linesEnd ?? 0) - selectedLines.location)
        let lines = lineContents(in: text, range: linesRange)
        let selectionStart = min(max(selection.location, linesRange.location), NSMaxRange(linesRange))
        let selectionEnd = min(max(NSMaxRange(selection), selectionStart), NSMaxRange(linesRange))
        var replacement = ""
        var oldLineStart = linesRange.location, newLineStart = linesRange.location
        var newSelectionStart = selectionStart, newSelectionEnd = selectionEnd
        for (lineIndex, line) in lines.enumerated() {
            let lineChange = change(line.content)
            let newContent = lineChange.map { lineChange in (line.content as NSString).replacingCharacters(in: lineChange.range, with: lineChange.replacement) } ?? line.content
            let contentLength = line.content.utf16.count
            let oldLineEnd = oldLineStart + contentLength + line.ending.utf16.count
            let isLastLine = lineIndex == lines.count - 1
            func mapped(_ position: Int) -> Int? {
                guard position >= oldLineStart, position < oldLineEnd || isLastLine else { return nil }
                return newLineStart + mappedColumn(position - oldLineStart, through: lineChange, contentLength: contentLength)
            }
            if let mappedStart = mapped(selectionStart) { newSelectionStart = mappedStart }
            if let mappedEnd = mapped(selectionEnd) { newSelectionEnd = mappedEnd }
            replacement += newContent + line.ending
            oldLineStart = oldLineEnd
            newLineStart += newContent.utf16.count + line.ending.utf16.count
        }
        let length = selection.length == 0 ? 0 : max(0, newSelectionEnd - newSelectionStart)
        return MarkdownTextEdit(range: linesRange, replacement: replacement, selectionAfter: NSRange(location: newSelectionStart, length: length))
    }

    /// Where a column of a line lands after `change`.
    private static func mappedColumn(_ column: Int, through change: LineChange?, contentLength: Int) -> Int {
        guard let change else { return column }
        let lengthChange = change.replacement.utf16.count - change.range.length
        // Past the line's text, in its line ending.
        if column > contentLength { return column + lengthChange }
        if column < change.range.location { return column }
        // At the start of replaced markup the position stays in front of it; an insertion
        // there pushes it along, so a cursor before a word stays before that word.
        if column == change.range.location, change.range.length > 0 { return column }
        if column < NSMaxRange(change.range) { return change.range.location + change.replacement.utf16.count }
        return column + lengthChange
    }

    // MARK: Lines

    struct Line {
        let content: String
        let ending: String
    }

    /// The whole lines that `range` touches, line endings included.
    static func lineRange(covering range: NSRange, in text: NSString) -> NSRange {
        let location = min(max(range.location, 0), text.length)
        let length = min(range.length, text.length - location)
        var lines = text.lineRange(for: NSRange(location: location, length: length))
        // A selection ending just after a line break does not include the next line.
        if length > 0, NSMaxRange(lines) > location + length, location + length > lines.location,
           isLineBreakUnit(text.character(at: location + length - 1)) {
            lines = text.lineRange(for: NSRange(location: location, length: length - 1))
        }
        return lines
    }

    static func lineContents(in text: NSString, range: NSRange) -> [Line] {
        var lines: [Line] = []
        var location = range.location
        while location < NSMaxRange(range) {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            lines.append(Line(content: text.substring(with: NSRange(location: location, length: contentsEnd - location)),
                              ending: text.substring(with: NSRange(location: contentsEnd, length: lineEnd - contentsEnd))))
            location = lineEnd
        }
        if lines.isEmpty { lines.append(Line(content: "", ending: "")) }
        return lines
    }

    /// The UTF-16 units that end a line for NSString: LF, CR (alone or before LF), next
    /// line, and the Unicode line and paragraph separators.
    private static func isLineBreakUnit(_ unit: unichar) -> Bool {
        unit == 10 || unit == 13 || unit == 0x85 || unit == 0x2028 || unit == 0x2029
    }
}
