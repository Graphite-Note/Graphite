/**
 * File: DraggedTextMove.swift
 * ---------------------------
 * Layer: Core
 * Description: Text dragged within a note and let go elsewhere in it, as one edit, so the move is one step of the
 *              note's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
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

    /// `edit(moving:to:in:)` with the numbered lists the lines leave and join counted again, as when an item is deleted or
    /// pasted. The lists in between keep their numbers.
    public static func edit(moving range: NSRange, to location: Int, in text: NSString, renumberingListsWithTabSize tabSize: Int) -> MarkdownTextEdit? {
        guard let plainMove = edit(moving: range, to: location, in: text) else { return nil }
        let movedText = text.substring(with: range)
        guard movedText.contains(where: \.isNewline) else { return plainMove }
        let moved = text.replacingCharacters(in: plainMove.range, with: plainMove.replacement) as NSString
        return counted(moved, movedTo: plainMove.selectionAfter, from: [location > range.location ? range.location : NSMaxRange(range)],
                       takenOutOf: [range], in: text, tabSize: tabSize)
    }

    /// The edit that moves the pieces of a selection, in the text's order, to `location` as `droppedText`, which is their text
    /// as the drag carries it, selected at its new place. The numbered lists at all places are counted again when a tab size
    /// is given. Nil when nothing moves, as for a place in one of the pieces.
    public static func edit(movingEachOf ranges: [NSRange], as droppedText: String, to location: Int, in text: NSString,
                            renumberingListsWithTabSize tabSize: Int?) -> MarkdownTextEdit? {
        guard !droppedText.isEmpty, !ranges.isEmpty, location >= 0, location <= text.length,
              ranges.allSatisfy({ range in NSMaxRange(range) <= text.length && (location <= range.location || location >= NSMaxRange(range)) })
        else { return nil }
        let moved = NSMutableString(string: text)
        for range in ranges.reversed() { moved.deleteCharacters(in: range) }
        var place = location
        var oldPlaces: [Int] = [], takenLength = 0
        for range in ranges {
            if range.location < location { place -= range.length }
            oldPlaces.append(range.location - takenLength + (range.location < location ? 0 : droppedText.utf16.count))
            takenLength += range.length
        }
        moved.insert(droppedText, at: place)
        guard !moved.isEqual(to: text as String) else { return nil }
        let movedRange = NSRange(location: place, length: droppedText.utf16.count)
        let changesLines = droppedText.contains(where: \.isNewline) || ranges.contains { range in text.substring(with: range).contains(where: \.isNewline) }
        guard let tabSize, changesLines else { return MarkdownEditing.edit(turning: text, into: moved, prefixLimit: .max, selectionAfter: movedRange) }
        return counted(moved, movedTo: movedRange, from: oldPlaces, takenOutOf: ranges, in: text, tabSize: tabSize)
    }

    /// The edit from `text` to `moved`, in which lines moved from `oldPlaces`, where `ranges` of `text` were, to `movedRange`,
    /// with the lists there counted again.
    private static func counted(_ moved: NSString, movedTo movedRange: NSRange, from oldPlaces: [Int], takenOutOf ranges: [NSRange], in text: NSString,
                                tabSize: Int) -> MarkdownTextEdit {
        let movesNumberedItem = moved.substring(with: movedRange).components(separatedBy: .newlines).contains { line in
            MarkdownListSyntax.listLine(line)?.orderedNumber != nil
        }
        let places = zip(oldPlaces, ranges).map { place, range in
            ListCountingPlace(range: NSRange(location: place, length: 0), countsItemBelow: movesNumberedItem,
                              listStart: MarkdownEditing.listStart(losingItemsIn: range, of: text, tabSize: tabSize))
        }
            + [ListCountingPlace(range: movedRange, holdsMovedItems: movesNumberedItem)]
        let counted = MarkdownEditing.countingLists(at: places, in: moved, selection: movedRange, tabSize: tabSize)
        return MarkdownEditing.edit(turning: text, into: counted.text, prefixLimit: .max, selectionAfter: counted.selection)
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

    /// `edit(dropping:takenFrom:onLinesOfItsOwnAt:in:)` for text dragged from several places of the same text, in the
    /// text's order; from none of it when it was copied or came from elsewhere.
    public static func edit(dropping droppedText: String, takenFromEachOf sourceRanges: [NSRange], onLinesOfItsOwnAt location: Int,
                            in text: NSString) -> MarkdownTextEdit? {
        guard sourceRanges.count > 1 else {
            return edit(dropping: droppedText, takenFrom: sourceRanges.first, onLinesOfItsOwnAt: location, in: text)
        }
        guard sourceRanges.allSatisfy({ range in NSMaxRange(range) <= text.length && (location <= range.location || location >= NSMaxRange(range)) })
        else { return nil }
        let remaining = NSMutableString(string: text)
        for range in sourceRanges.reversed() { remaining.deleteCharacters(in: range) }
        let place = location - sourceRanges.reduce(0) { length, range in range.location < location ? length + range.length : length }
        guard let insertion = edit(dropping: droppedText, takenFrom: nil, onLinesOfItsOwnAt: place, in: remaining) else { return nil }
        let moved = remaining.replacingCharacters(in: insertion.range, with: insertion.replacement) as NSString
        return MarkdownEditing.edit(turning: text, into: moved, prefixLimit: .max, selectionAfter: insertion.selectionAfter)
    }
}
