/**
 * File: DraggedTextMove.swift
 * ---------------------------
 * Layer: Core
 * Description: Text dragged within a note and let go elsewhere in it, as one edit, so the move is one step of the
 *              note's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/11/2026
 */

import Foundation

/// Moving a run of a note's text to another place in the same note, as a drag within the
/// editor does. The move is one edit over the span from the first place to the last, so it is
/// one step of the history and undoing it puts the text back where it was.
public enum DraggedTextMove {
    /// The edit that moves `range` of `text` to `location`, a place in the text as it is before
    /// the move, with the moved text selected at its new place. Nil when nothing moves: an empty
    /// range, a range outside the text, or a place inside the range or at one of its edges.
    public static func edit(moving range: NSRange, to location: Int, in text: NSString) -> MarkdownTextEdit? {
        guard range.length > 0, range.location >= 0, NSMaxRange(range) <= text.length, location >= 0, location <= text.length else { return nil }
        guard location < range.location || location > NSMaxRange(range) else { return nil }
        let movedText = text.substring(with: range)
        if location > NSMaxRange(range) {
            // Later in the note: the text between the range and the place moves up in front of it.
            let between = text.substring(with: NSRange(location: NSMaxRange(range), length: location - NSMaxRange(range)))
            let spanned = NSRange(location: range.location, length: location - range.location)
            let movedLocation = range.location + (between as NSString).length
            return MarkdownTextEdit(range: spanned, replacement: between + movedText,
                                    selectionAfter: NSRange(location: movedLocation, length: range.length))
        }
        // Earlier in the note: the moved text goes in front of the text between the place and the range.
        let between = text.substring(with: NSRange(location: location, length: range.location - location))
        let spanned = NSRange(location: location, length: NSMaxRange(range) - location)
        return MarkdownTextEdit(range: spanned, replacement: movedText + between, selectionAfter: NSRange(location: location, length: range.length))
    }

    /// The edit that puts `droppedText` on lines of its own at `location`, set apart by blank lines from the text around
    /// it, and takes it from `sourceRange` when it was dragged from the same text. The cursor goes after it. Nil when there
    /// is nothing to drop, or it is let go on itself.
    public static func edit(dropping droppedText: String, takenFrom sourceRange: NSRange?, onLinesOfItsOwnAt location: Int,
                            in text: NSString) -> MarkdownTextEdit? {
        let block = droppedText.trimmingCharacters(in: .newlines)
        guard !block.isEmpty, location >= 0, location <= text.length else { return nil }
        let insertion = MarkdownBlockInsertion.text(inserting: block, into: text, replacing: NSRange(location: location, length: 0),
                                                    separatedByBlankLines: true)
        let writtenLength = insertion.trimmingCharacters(in: .newlines).utf16.count
        let endInInsertion = insertion.prefix { character in character.isNewline }.utf16.count + writtenLength
        guard let sourceRange, sourceRange.length > 0 else {
            return MarkdownTextEdit(range: NSRange(location: location, length: 0), replacement: insertion,
                                    selectionAfter: NSRange(location: location + endInInsertion, length: 0))
        }
        guard NSMaxRange(sourceRange) <= text.length, location < sourceRange.location || location > NSMaxRange(sourceRange) else { return nil }
        if location > NSMaxRange(sourceRange) {
            let between = text.substring(with: NSRange(location: NSMaxRange(sourceRange), length: location - NSMaxRange(sourceRange)))
            return MarkdownTextEdit(range: NSRange(location: sourceRange.location, length: location - sourceRange.location), replacement: between + insertion,
                                    selectionAfter: NSRange(location: sourceRange.location + between.utf16.count + endInInsertion, length: 0))
        }
        let between = text.substring(with: NSRange(location: location, length: sourceRange.location - location))
        return MarkdownTextEdit(range: NSRange(location: location, length: NSMaxRange(sourceRange) - location), replacement: insertion + between,
                                selectionAfter: NSRange(location: location + endInInsertion, length: 0))
    }
}
