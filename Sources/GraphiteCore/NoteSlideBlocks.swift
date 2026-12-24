/**
 * File: NoteSlideBlocks.swift
 * ---------------------------
 * Layer: Core
 * Description: Blocks put under a note's slides, such as the ink of a talk kept as drawings, as one edit of the
 *              note, with the places found again when the note changed since its slides were read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A block, such as an embed, for the slide that has `slideRange` of the note its slides were read from.
public struct NoteSlideBlock: Equatable, Sendable {
    public let slideRange: NSRange
    public let block: String

    public init(slideRange: NSRange, block: String) {
        self.slideRange = slideRange
        self.block = block
    }
}

extension NoteSlides {
    /// One edit that puts each block under the last line of its slide, an empty line around it, so the separator after
    /// it stays a separator and one undo takes every block out again. Nil without blocks.
    /// - Parameters:
    ///   - original: The note as it was when its slides were read.
    ///   - current: The note now. A slide whose end cannot be found again in it has its block at the note's end.
    ///   - selection: The person's selection, which stays on its text.
    public static func edit(placing blocks: [NoteSlideBlock], ofSlidesIn original: String, into current: String,
                            selection: NSRange) -> MarkdownTextEdit? {
        let originalText = original as NSString, currentText = current as NSString
        let endOfNote = endOfLastLine(of: NSRange(location: 0, length: currentText.length), in: currentText)
        let insertions = blocks.map { block in
            let slideEnd = NSRange(location: endOfLastLine(of: block.slideRange, in: originalText), length: 0)
            let place = NoteTextPlace.range(slideEnd, chosenIn: original, currentText: current)?.location ?? endOfNote
            let text = MarkdownBlockInsertion.text(inserting: block.block, into: currentText, replacing: NSRange(location: place, length: 0),
                                                   separatedByBlankLines: true)
            return (place: place, text: text)
        }.enumerated().sorted { left, right in
            // Two blocks at one place keep the order of their slides.
            (left.element.place, left.offset) < (right.element.place, right.offset)
        }.map(\.element)
        guard let first = insertions.first, let last = insertions.last else { return nil }
        var replacement = "", copiedUpTo = first.place
        for insertion in insertions {
            replacement += currentText.substring(with: NSRange(location: copiedUpTo, length: insertion.place - copiedUpTo)) + insertion.text
            copiedUpTo = insertion.place
        }
        func moved(_ location: Int) -> Int {
            insertions.reduce(location) { place, insertion in insertion.place < location ? place + insertion.text.utf16.count : place }
        }
        let selectionStart = moved(selection.location), selectionEnd = max(moved(NSMaxRange(selection)), selectionStart)
        return MarkdownTextEdit(range: NSRange(location: first.place, length: last.place - first.place), replacement: replacement,
                                selectionAfter: NSRange(location: selectionStart, length: selectionEnd - selectionStart))
    }

    /// The end of the last line of `range` that is not blank; the range's start when every line is.
    private static func endOfLastLine(of range: NSRange, in text: NSString) -> Int {
        let bounded = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        let lastCharacter = text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: .backwards, range: bounded)
        return lastCharacter.location == NSNotFound ? bounded.location : NSMaxRange(lastCharacter)
    }
}

/// Finds a place of a note again after the note changed.
public enum NoteTextPlace {
    /// Where a range chosen in `originalText` is in `currentText`, the same note's text some time later. Text changed only
    /// before the range, or only after it, leaves the range on the same characters. Nil when the range itself, or text on
    /// both sides of it, changed.
    public static func range(_ range: NSRange, chosenIn originalText: String, currentText: String) -> NSRange? {
        let originalUnits = originalText.utf16, currentUnits = currentText.utf16
        let rangeEnd = NSMaxRange(range)
        guard range.location >= 0, range.length >= 0, rangeEnd <= originalUnits.count else { return nil }
        if rangeEnd <= currentUnits.count, originalUnits.prefix(rangeEnd).elementsEqual(currentUnits.prefix(rangeEnd)) { return range }
        let followingLength = originalUnits.count - range.location
        guard followingLength <= currentUnits.count,
              originalUnits.suffix(followingLength).elementsEqual(currentUnits.suffix(followingLength)) else { return nil }
        return NSRange(location: currentUnits.count - followingLength, length: range.length)
    }
}
