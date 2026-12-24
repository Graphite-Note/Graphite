/**
 * File: MarkdownPiecesEditing.swift
 * ---------------------------------
 * Layer: Core
 * Description: Edits of a selection of several pieces: replaced or deleted together, their lines indented or moved, each as one edit.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// The pieces of every selection here are in the text's order and do not overlap, as a text view keeps them.
extension MarkdownEditing {
    /// `insertedText` in place of the first piece, the other pieces taken out, with the cursor after it. Each piece that takes
    /// a line break with it has the numbered list there counted again when a tab size is given.
    public static func replacing(pieces: [NSRange], with insertedText: String, in text: NSString,
                                 renumberingListsWithTabSize tabSize: Int?) -> MarkdownTextEdit? {
        guard let first = pieces.first, let last = pieces.last, NSMaxRange(last) <= text.length else { return nil }
        let changed = NSMutableString(string: text)
        for piece in pieces.reversed() { changed.deleteCharacters(in: piece) }
        changed.insert(insertedText, at: first.location)
        let cursor = NSRange(location: first.location + insertedText.utf16.count, length: 0)
        guard let tabSize else { return edit(turning: text, into: changed, prefixLimit: .max, selectionAfter: cursor) }
        var places: [ListCountingPlace] = [], shift = 0
        for (index, piece) in pieces.enumerated() {
            let written = index == 0 ? insertedText : ""
            if written.contains(where: \.isNewline) || text.substring(with: piece).contains(where: \.isNewline) {
                places.append(ListCountingPlace(range: NSRange(location: piece.location + shift, length: written.utf16.count),
                                                listStart: listStart(losingItemsIn: piece, of: text, tabSize: tabSize)))
            }
            shift += written.utf16.count - piece.length
        }
        let counted = countingLists(at: places, in: changed, selection: cursor, tabSize: tabSize)
        return edit(turning: text, into: counted.text, prefixLimit: .max, selectionAfter: counted.selection)
    }

    /// The lines of every piece one level in, or out, as `indenting` and `outdenting` do for one selection. Lines nested under
    /// a piece move with it once, also when they are selected too.
    public static func changingIndentation(ofEach pieces: [NSRange], outdents: Bool, in text: NSString, indentUnit: String,
                                           tabSize: Int) -> (edit: MarkdownTextEdit, selectionsAfter: [NSRange]) {
        var pieceLines = PieceLines(pieces: pieces, in: text)
        var firstFreeLine = 0
        for group in pieceLines.groups {
            guard group.upperBound >= firstFreeLine else { continue }
            let working = pieceLines.working
            let selection = pieceLines.contents(of: max(group.lowerBound, firstFreeLine)...group.upperBound)
            let nestedLinesEnd = endOfNestedLines(under: selection, in: working, tabSize: tabSize, onlyWhenIndented: outdents)
            let edit = outdents ? outdenting(in: working, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
                : indenting(in: working, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
            firstFreeLine = pieceLines.lines.firstIndex { line in line.location >= nestedLinesEnd } ?? pieceLines.lines.count
            pieceLines.make(edit)
        }
        return pieceLines.result(from: text)
    }

    /// The lines of every piece moved up or down by one line, as `movingLines` moves those of one selection. Lines that stand
    /// at the note's start or end already stay. Nil when none can move.
    public static func movingLines(up: Bool, ofEach pieces: [NSRange], in text: NSString) -> (edit: MarkdownTextEdit, selectionsAfter: [NSRange])? {
        var pieceLines = PieceLines(pieces: pieces, in: text)
        let groups = pieceLines.groups
        for index in up ? Array(groups.indices) : groups.indices.reversed() {
            guard let edit = movingLines(up: up, in: pieceLines.working, selection: pieceLines.contents(of: groups[index])) else { continue }
            pieceLines.make(edit)
            pieceLines.movedLineCounts[index] = up ? -1 : 1
        }
        return pieceLines.movedLineCounts.contains { count in count != 0 } ? pieceLines.result(from: text) : nil
    }
}

/// The lines of a selection's pieces in a text that is edited step by step. The edits keep the number of lines, so a piece is
/// found again by its line.
private struct PieceLines {
    private(set) var working: NSString
    /// The text's lines without their line breaks; an empty one after a last line break.
    private(set) var lines: [NSRange]
    private let linesBefore: [NSRange]
    private let textBefore: NSString
    private let pieces: [NSRange]
    /// The lines each run of pieces touches; pieces on the same or on neighbouring lines are one run.
    let groups: [ClosedRange<Int>]
    /// How many lines each group moved down.
    var movedLineCounts: [Int]

    init(pieces: [NSRange], in text: NSString) {
        working = text
        textBefore = text
        self.pieces = pieces
        let lines = Self.lines(of: text)
        self.lines = lines
        linesBefore = lines
        var groups: [ClosedRange<Int>] = []
        for piece in pieces {
            let firstLine = Self.line(at: piece.location, in: lines)
            // A piece that ends with a line break does not reach into the next line.
            let lastLine = max(firstLine, Self.line(at: max(piece.location, NSMaxRange(piece) - 1), in: lines))
            if let last = groups.last, firstLine <= last.upperBound + 1 {
                groups[groups.count - 1] = last.lowerBound...max(last.upperBound, lastLine)
            } else {
                groups.append(firstLine...lastLine)
            }
        }
        self.groups = groups
        movedLineCounts = groups.map { _ in 0 }
    }

    /// The text of the lines from the first to the last. The last line break is part of it only after an empty line, which a
    /// selection that ends at its start does not reach.
    func contents(of lineNumbers: ClosedRange<Int>) -> NSRange {
        let start = lines[lineNumbers.lowerBound].location, lastLine = lines[lineNumbers.upperBound]
        let takesLineBreak = lastLine.length == 0 && lineNumbers.upperBound + 1 < lines.count
        return NSRange(location: start, length: (takesLineBreak ? lines[lineNumbers.upperBound + 1].location : NSMaxRange(lastLine)) - start)
    }

    mutating func make(_ edit: MarkdownTextEdit) {
        working = working.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        lines = Self.lines(of: working)
    }

    /// Everything done so far as one edit of `text`, with the pieces where they are now.
    func result(from text: NSString) -> (edit: MarkdownTextEdit, selectionsAfter: [NSRange]) {
        let selectionsAfter = pieces.map { piece in
            let firstLine = Self.line(at: piece.location, in: linesBefore)
            let group = groups.firstIndex { group in group.contains(firstLine) } ?? 0
            let start = place(of: piece.location, movedBy: movedLineCounts[group], staysAtLineStart: false)
            let end = place(of: NSMaxRange(piece), movedBy: movedLineCounts[group], staysAtLineStart: piece.length > 0)
            return NSRange(location: start, length: max(0, end - start))
        }
        return (MarkdownEditing.edit(turning: text, into: working, prefixLimit: .max, selectionAfter: selectionsAfter.first ?? NSRange()), selectionsAfter)
    }

    /// Where a place is now: as far from its line's end as before, as only what a line starts with changes.
    private func place(of location: Int, movedBy lineCount: Int, staysAtLineStart: Bool) -> Int {
        let line = Self.line(at: location, in: linesBefore)
        let lineBefore = linesBefore[line]
        guard lines.indices.contains(line + lineCount) else { return working.length }
        let lineNow = lines[line + lineCount]
        let keepsItsText = working.substring(with: lineNow).hasSuffix(textBefore.substring(with: lineBefore))
        if location == lineBefore.location, staysAtLineStart || !keepsItsText { return lineNow.location }
        return max(lineNow.location, NSMaxRange(lineNow) - max(0, NSMaxRange(lineBefore) - location))
    }

    private static func lines(of text: NSString) -> [NSRange] {
        var lines: [NSRange] = [], location = 0, endsWithLineBreak = true
        while location < text.length {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            lines.append(NSRange(location: location, length: contentsEnd - location))
            endsWithLineBreak = contentsEnd < lineEnd
            location = lineEnd
        }
        if endsWithLineBreak { lines.append(NSRange(location: text.length, length: 0)) }
        return lines
    }

    /// The number of the line `location` is in.
    private static func line(at location: Int, in lines: [NSRange]) -> Int {
        max(0, (lines.firstIndex { line in line.location > location } ?? lines.count) - 1)
    }
}
