/**
 * File: MarkdownSelectionEditing.swift
 * ------------------------------------
 * Layer: Core
 * Description: The moves and deletions of the iPhone's writing panels on a note's text: the cursor and each edge of a
 *              selection moved by a character or a line, the block at the cursor selected or deleted, a selection
 *              deleted with its line break when it holds whole lines, and a footnote added with its definition.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// A move of the cursor or of a selection's edge: sideways by one character, up or down by one line of the note's text.
public enum TextMoveDirection: CaseIterable, Sendable {
    case left, right, up, down
}

/// The edge of a selection that the block pad's selection mode moves.
public enum SelectionEdge: CaseIterable, Sendable {
    case start, end
}

extension MarkdownEditing {
    // MARK: Moving

    /// Where the cursor goes from `location`: one whole character (an emoji, a letter with its accent, a CRLF) to the left
    /// or right, or the same column of the line above or below, kept inside that line. At the note's start or end, and on
    /// its first or last line for a move up or down, it stays where it is.
    public static func location(movedFrom location: Int, _ direction: TextMoveDirection, in text: NSString) -> Int {
        let location = min(max(location, 0), text.length)
        switch direction {
        case .left:
            return location == 0 ? 0 : text.rangeOfComposedCharacterSequence(at: location - 1).location
        case .right:
            return location == text.length ? location : NSMaxRange(text.rangeOfComposedCharacterSequence(at: location))
        case .up:
            return locationOnAdjacentLine(from: location, isBelow: false, in: text)
        case .down:
            return locationOnAdjacentLine(from: location, isBelow: true, in: text)
        }
    }

    /// The cursor pad's move: a selection first gives way to its edge in the arrow's direction, as the keyboard's arrows
    /// do, and up and down move on from that edge.
    public static func cursor(moved direction: TextMoveDirection, from selection: NSRange, in text: NSString) -> NSRange {
        let start = min(max(selection.location, 0), text.length)
        let end = min(max(NSMaxRange(selection), start), text.length)
        let location: Int
        switch direction {
        case .left: location = end > start ? start : self.location(movedFrom: start, .left, in: text)
        case .right: location = end > start ? end : self.location(movedFrom: end, .right, in: text)
        case .up: location = self.location(movedFrom: start, .up, in: text)
        case .down: location = self.location(movedFrom: end, .down, in: text)
        }
        return NSRange(location: location, length: 0)
    }

    /// The selection with one edge moved, as selection mode moves it: a cursor grows into a selection from where it is; an
    /// edge that would pass the other one stays where it is, and two edges that meet leave a cursor there.
    public static func selection(movingEdge edge: SelectionEdge, _ direction: TextMoveDirection, of selection: NSRange,
                                 in text: NSString) -> NSRange {
        let start = min(max(selection.location, 0), text.length)
        let end = min(max(NSMaxRange(selection), start), text.length)
        switch edge {
        case .start:
            let movedStart = location(movedFrom: start, direction, in: text)
            return movedStart <= end ? NSRange(location: movedStart, length: end - movedStart) : NSRange(location: start, length: end - start)
        case .end:
            let movedEnd = location(movedFrom: end, direction, in: text)
            return movedEnd >= start ? NSRange(location: start, length: movedEnd - start) : NSRange(location: start, length: end - start)
        }
    }

    private static func locationOnAdjacentLine(from location: Int, isBelow: Bool, in text: NSString) -> Int {
        var lineStart = 0, lineEnd = 0, contentsEnd = 0
        text.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
        if isBelow, lineEnd == contentsEnd { return location }
        if !isBelow, lineStart == 0 { return location }
        var targetStart = 0, targetContentsEnd = 0
        text.getLineStart(&targetStart, end: nil, contentsEnd: &targetContentsEnd,
                          for: NSRange(location: isBelow ? lineEnd : lineStart - 1, length: 0))
        let target = min(targetStart + location - lineStart, targetContentsEnd)
        // A column inside an emoji of the other line lands before that emoji.
        return target < targetContentsEnd ? text.rangeOfComposedCharacterSequence(at: target).location : target
    }

    // MARK: Blocks

    /// The block at `location`, as Select Block selects it: its line's text after any quote, list, task or heading marker,
    /// with the lines nested under a list item (its children and their continuation lines), up to the end of the last of
    /// them without its line break.
    public static func blockRange(at location: Int, in text: NSString) -> NSRange {
        let lineRange = text.lineRange(for: NSRange(location: min(max(location, 0), text.length), length: 0))
        let line = lineContents(in: text, range: lineRange).first?.content ?? ""
        let start = lineRange.location + contentStart(ofLine: line)
        let nestedEnd = endOfNestedLines(under: NSRange(location: lineRange.location, length: 0), in: text, tabSize: 4)
        let lastLine = text.lineRange(for: NSRange(location: max(nestedEnd - 1, lineRange.location), length: 0))
        var contentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: lastLine.location, length: 0))
        return NSRange(location: start, length: max(contentsEnd - start, 0))
    }

    /// The delete button of the block pad: the block at the cursor (`blockRange`) goes with its whole lines and one line
    /// break, so no empty line is left behind; the numbered items after it are counted again.
    public static func deletingBlock(at selection: NSRange, in text: NSString) -> MarkdownTextEdit {
        let block = blockRange(at: selection.location, in: text)
        let firstLine = text.lineRange(for: NSRange(location: block.location, length: 0))
        return renumberingListsBeside(deletingWholeLines(from: firstLine.location, to: NSMaxRange(block), in: text), in: text, tabSize: 4)
    }

    /// Deletes the selection; one that starts at the text of a line (before it, or right after its marker) and ends at a
    /// line's end takes those whole lines and one line break with it, and the numbered items after them are counted again.
    /// Nil for an empty selection.
    public static func deletingSelection(_ selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        let start = min(max(selection.location, 0), text.length)
        let end = min(NSMaxRange(selection), text.length)
        guard end > start else { return nil }
        let firstLine = text.lineRange(for: NSRange(location: start, length: 0))
        let firstLineText = lineContents(in: text, range: firstLine).first?.content ?? ""
        let startsAtText = start <= firstLine.location + contentStart(ofLine: firstLineText)
        var contentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: end, length: 0))
        guard startsAtText, end == contentsEnd else {
            let deletion = MarkdownTextEdit(range: NSRange(location: start, length: end - start), replacement: "",
                                            selectionAfter: NSRange(location: start, length: 0))
            return NSMaxRange(firstLine) > end ? deletion : renumberingListsBeside(deletion, in: text, tabSize: 4)
        }
        return renumberingListsBeside(deletingWholeLines(from: firstLine.location, to: end, in: text), in: text, tabSize: 4)
    }

    /// The lines from `lineStart` to `contentsEnd` (the end of a line's text), with the line break after them, or the one
    /// before them for the note's last line; the cursor goes where they were.
    private static func deletingWholeLines(from lineStart: Int, to contentsEnd: Int, in text: NSString) -> MarkdownTextEdit {
        var range = NSRange(location: lineStart, length: contentsEnd - lineStart)
        if contentsEnd < text.length {
            range.length = NSMaxRange(text.lineRange(for: NSRange(location: contentsEnd, length: 0))) - lineStart
        } else if lineStart > 0 {
            var previousContentsEnd = 0
            text.getLineStart(nil, end: nil, contentsEnd: &previousContentsEnd, for: NSRange(location: lineStart - 1, length: 0))
            range = NSRange(location: previousContentsEnd, length: contentsEnd - previousContentsEnd)
        }
        return MarkdownTextEdit(range: range, replacement: "", selectionAfter: NSRange(location: range.location, length: 0))
    }

    /// Where a line's own text starts: after its quote markers, list marker and checkbox, and heading marker.
    static func contentStart(ofLine line: String) -> Int {
        let markupLength = MarkdownListSyntax.listLine(line)?.prefixLength ?? 0
        return markupLength + MarkdownHeadingSyntax.markerLength(of: (line as NSString).substring(from: markupLength))
    }

    // MARK: Words

    /// The word around `location`: letters, digits, and joining marks, `’` only between letters, since it also closes a quotation.
    static func wordRange(at location: Int, in text: NSString) -> NSRange? {
        func isWordCharacter(_ index: Int) -> Bool {
            guard let scalar = scalar(containingUnitAt: index, in: text) else { return false }
            if scalar == "’" { return isLetterOrDigit(index - 1) && isLetterOrDigit(index + 1) }
            return CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "'"
        }
        func isLetterOrDigit(_ index: Int) -> Bool {
            scalar(containingUnitAt: index, in: text).map(CharacterSet.alphanumerics.contains) ?? false
        }
        guard isWordCharacter(location - 1) || isWordCharacter(location) else { return nil }
        var start = location, end = location
        while isWordCharacter(start - 1) { start -= 1 }
        while isWordCharacter(end) { end += 1 }
        // A cursor between words, or at a word's edge next to punctuation, has no word.
        guard end > start, start < location || end > location else { return nil }
        return NSRange(location: start, length: end - start)
    }

    // MARK: Footnotes

    /// Obsidian's Insert footnote: `[^n]` after the selection, `n` one more than the highest number the note's footnotes
    /// use, and its definition `[^n]: ` on a line of its own at the note's end, where the cursor goes to write it.
    public static func insertingFootnote(in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let insertionPoint = min(max(NSMaxRange(selection), 0), text.length)
        let label = "[^\(highestFootnoteNumber(in: text) + 1)]"
        let following = text.substring(from: insertionPoint)
        let body = text.substring(to: insertionPoint) + label + following
        // A blank line sets the definitions apart from the text; a definition already last keeps the new one beside it.
        let trailingLineBreaks = body.reversed().prefix(while: NoteLineBreaks.isLineBreak).count
        let lastLine = body.dropLast(trailingLineBreaks).split(omittingEmptySubsequences: false, whereSeparator: NoteLineBreaks.isLineBreak).last ?? ""
        let followsDefinition = lastLine.hasPrefix("[^") && lastLine.contains("]:")
        let separator = String(repeating: NoteLineBreaks.lineBreak(in: body), count: max((followsDefinition ? 1 : 2) - trailingLineBreaks, 0))
        let replacement = label + following + separator + label + ": "
        let replacedRange = NSRange(location: insertionPoint, length: text.length - insertionPoint)
        return MarkdownTextEdit(range: replacedRange, replacement: replacement,
                                selectionAfter: NSRange(location: insertionPoint + replacement.utf16.count, length: 0))
    }

    /// The highest number written as `[^n]` in the note; 0 when there is none.
    private static func highestFootnoteNumber(in text: NSString) -> Int {
        var highest = 0
        var searchRange = NSRange(location: 0, length: text.length)
        while true {
            let opening = text.range(of: "[^", options: .literal, range: searchRange)
            guard opening.location != NSNotFound else { return highest }
            var index = NSMaxRange(opening)
            var number = 0
            while index < text.length, let digit = digitValue(text.character(at: index)), number < 100_000 {
                number = number * 10 + digit
                index += 1
            }
            if index > NSMaxRange(opening), index < text.length, text.character(at: index) == 0x5D { highest = max(highest, number) }
            searchRange = NSRange(location: NSMaxRange(opening), length: text.length - NSMaxRange(opening))
        }
    }

    private static func digitValue(_ unit: unichar) -> Int? {
        (0x30...0x39).contains(unit) ? Int(unit - 0x30) : nil
    }
}
