/**
 * File: TextMerging.swift
 * -----------------------
 * Layer: UI
 * Description: One text from two that were made from the same older text: what was typed, and what a plugin or a
 *              rename wrote meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension TextDifference {
    /// A place where one text differs from another: what is replaced in the older, and by what in the newer.
    typealias ChangedPlace = (replacedRange: NSRange, replacementRange: NSRange)

    /// `otherText` with what changed from `baseText` to `editedText`, or nil when both changed the same place. A writer
    /// that had the edited text already keeps it once.
    ///
    /// Each text is looked at place by place: a plugin that dates a note and ends it with a new line, or a rename that
    /// updates two links, changed two places and nothing between them. Taken as one change from the first to the last,
    /// a letter typed at its end was put on the line after, or a second time beside itself, and one typed inside it
    /// brought the question about two versions.
    static func merging(edit editedText: String, with otherText: String, bothMadeFrom baseText: String) -> String? {
        let base = baseText as NSString, edited = editedText as NSString, other = otherText as NSString
        if edited.isEqual(other) { return otherText }
        let typedPlaces = changedPlaces(from: base, to: edited), otherPlaces = changedPlaces(from: base, to: other)
        let placesChangedSinceTyping = changedPlaces(from: edited, to: other)
        if isMade(from: edited, holding: typedPlaces, placesChangedSince: placesChangedSinceTyping, placesChangedSinceBase: otherPlaces) { return otherText }
        let merged = NSMutableString(string: other)
        for typed in typedPlaces.reversed() {
            let typedText = edited.substring(with: typed.replacementRange)
            var movedBy = 0
            for elsewhere in otherPlaces {
                // Two texts put in at one place cannot be told from one text written in two versions.
                guard areApart(typed.replacedRange, elsewhere.replacedRange),
                      typed.replacedRange.location != elsewhere.replacedRange.location else { return nil }
                // Written anew right beside it, with the typing in it: whether the writer had that cannot be told either.
                let touches = typed.replacedRange.location == NSMaxRange(elsewhere.replacedRange)
                    || NSMaxRange(typed.replacedRange) == elsewhere.replacedRange.location
                if touches, !typedText.isEmpty, other.substring(with: elsewhere.replacementRange).contains(typedText) { return nil }
                guard elsewhere.replacedRange.location < typed.replacedRange.location else { continue }
                movedBy += elsewhere.replacementRange.length - elsewhere.replacedRange.length
            }
            merged.replaceCharacters(in: NSRange(location: typed.replacedRange.location + movedBy, length: typed.replacedRange.length),
                                     with: typedText)
        }
        return merged as String
    }

    /// Whether a text was made from the edited one, what was typed still whole in it, rather than from the older one.
    /// What was typed being there is not enough: a second "l" typed at the end of "hel" looks kept in "Hel", which was
    /// made from "hel", and was dropped. So the text it takes less to make it from is the one.
    private static func isMade(from edited: NSString, holding typedPlaces: [ChangedPlace], placesChangedSince: [ChangedPlace],
                               placesChangedSinceBase: [ChangedPlace]) -> Bool {
        func size(of places: [ChangedPlace]) -> Int {
            places.reduce(0) { total, place in total + place.replacedRange.length + place.replacementRange.length }
        }
        guard size(of: placesChangedSince) < size(of: placesChangedSinceBase) else { return false }
        return typedPlaces.allSatisfy { typed in
            placesChangedSince.allSatisfy { changed in
                // Text taken out leaves nothing to find: a change right there may be the older text's.
                typed.replacementRange.length > 0 ? areApart(typed.replacementRange, changed.replacedRange)
                    : NSMaxRange(changed.replacedRange) < typed.replacementRange.location || changed.replacedRange.location > typed.replacementRange.location
            }
        }
    }

    private static func areApart(_ first: NSRange, _ second: NSRange) -> Bool {
        NSMaxRange(first) <= second.location || first.location >= NSMaxRange(second)
    }

    // MARK: Places

    /// The most lines compared one by one, both texts together. More lines than these between the first and the last
    /// change are taken as one place, as comparing them takes longer the more they differ.
    private static let maximumLinesCompared = 2_000

    /// Where `newText` differs from `oldText`, in order, narrowed to the characters that changed. Lines beside each other
    /// are one place when others came or went among them.
    static func changedPlaces(from oldText: NSString, to newText: NSString) -> [ChangedPlace] {
        guard let wholeChange = changedRanges(from: oldText, to: newText) else { return [] }
        // Compared as `NSString`, by their characters: Swift's strings are equal in either form of an accent.
        let oldLines = lines(of: oldText), newLines = lines(of: newText)
        var firstLine = 0, oldEnd = oldLines.count, newEnd = newLines.count
        while firstLine < min(oldEnd, newEnd), oldLines[firstLine] == newLines[firstLine] { firstLine += 1 }
        while min(oldEnd, newEnd) > firstLine, oldLines[oldEnd - 1] == newLines[newEnd - 1] { oldEnd -= 1; newEnd -= 1 }
        guard oldEnd + newEnd - 2 * firstLine <= maximumLinesCompared else { return [wholeChange] }

        let oldStarts = lineStarts(of: oldLines), newStarts = lineStarts(of: newLines)
        return changedBlocks(from: oldLines[firstLine..<oldEnd], to: newLines[firstLine..<newEnd]).compactMap { oldBlock, newBlock in
            let oldRange = NSRange(oldStarts[oldBlock.lowerBound]..<oldStarts[oldBlock.upperBound])
            let newRange = NSRange(newStarts[newBlock.lowerBound]..<newStarts[newBlock.upperBound])
            guard let change = changedRanges(from: oldText.substring(with: oldRange) as NSString,
                                             to: newText.substring(with: newRange) as NSString) else { return nil }
            return (change.replacedRange.shifted(by: oldRange.location), change.replacementRange.shifted(by: newRange.location))
        }
    }

    /// The lines that changed, by their numbers in each text. As many lines as before were each changed by themselves,
    /// as the links of a list are by a rename.
    private static func changedBlocks(from oldLines: ArraySlice<NSString>, to newLines: ArraySlice<NSString>) -> [(old: Range<Int>, new: Range<Int>)] {
        var removedLines = IndexSet(), insertedLines = IndexSet()
        for change in Array(newLines).difference(from: Array(oldLines)) {
            switch change {
            case .remove(let offset, _, _): removedLines.insert(oldLines.startIndex + offset)
            case .insert(let offset, _, _): insertedLines.insert(newLines.startIndex + offset)
            }
        }
        var blocks: [(old: Range<Int>, new: Range<Int>)] = []
        var oldLine = oldLines.startIndex, newLine = newLines.startIndex
        while oldLine < oldLines.endIndex || newLine < newLines.endIndex {
            let firstOldLine = oldLine, firstNewLine = newLine
            while removedLines.contains(oldLine) { oldLine += 1 }
            while insertedLines.contains(newLine) { newLine += 1 }
            if oldLine - firstOldLine == newLine - firstNewLine {
                for (old, new) in zip(firstOldLine..<oldLine, firstNewLine..<newLine) { blocks.append((old..<old + 1, new..<new + 1)) }
            } else {
                blocks.append((firstOldLine..<oldLine, firstNewLine..<newLine))
            }
            // The line after them is the same in both.
            oldLine += 1; newLine += 1
        }
        return blocks
    }

    /// The lines, each with its line break.
    private static func lines(of text: NSString) -> [NSString] {
        var lines: [NSString] = []
        var location = 0
        while location < text.length {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            lines.append(text.substring(with: lineRange) as NSString)
            location = NSMaxRange(lineRange)
        }
        return lines
    }

    /// Where each line starts, and where the last one ends.
    private static func lineStarts(of lines: [NSString]) -> [Int] {
        lines.reduce(into: [0]) { starts, line in starts.append((starts.last ?? 0) + line.length) }
    }
}
