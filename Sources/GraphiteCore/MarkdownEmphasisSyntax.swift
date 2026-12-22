/**
 * File: MarkdownEmphasisSyntax.swift
 * ----------------------------------
 * Layer: Core
 * Description: The bold and italic of one line of source, its `*` and `_` runs paired as the reading view pairs them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// Bold and italic for the editor, found as CommonMark pairs delimiter runs, so `***both***`, `*a **b** c*` and
/// `*file_name*` read as in the reading view. As there (`ReadingEmphasisDelimiters`), a pair of `*`, `**` or `__` also
/// counts where punctuation stands between a delimiter and its text, as in `**Note:**text`, which Obsidian draws bold.
enum MarkdownEmphasisSyntax {
    struct Element: Equatable {
        /// The element with its delimiters.
        let range: NSRange
        /// 2 for bold, 1 for italic.
        let delimiterLength: Int
        /// The element with every delimiter its two runs write: the whole `***both***` for its bold and its italic, whose
        /// markers show and hide together.
        var wholeRange: NSRange
    }

    private struct DelimiterRun {
        let character: unichar
        let length: Int
        /// CommonMark's rules for the characters on each side.
        let canOpen: Bool
        let canClose: Bool
        /// Whether it pairs with a run of its own length across punctuation, which CommonMark's rules refuse.
        let opensAcrossPunctuation: Bool
        let closesAcrossPunctuation: Bool
        /// The delimiters not yet used: a run opens from its end and closes from its start.
        var start: Int
        var end: Int
        var remaining: Int { end - start }
    }

    /// What a closing run found no opening run for, so a run like it does not look through the same runs again.
    private struct ClosingKind: Hashable {
        let character: unichar
        let canOpen: Bool
        let canClose: Bool
        /// Lengths from 3 up pair alike when they leave the same remainder.
        let lengthClass: Int
    }

    /// The elements in `range` of `line`, bold before italic, each in the order of its start.
    static func elements(in line: NSString, range: NSRange) -> [Element] {
        var runs = delimiterRuns(in: line, range: range)
        var elements: [Element] = []
        // The runs passed that can still open, by index. A pair takes the runs inside it off, so no run is passed over again
        // and again: a line of thousands of delimiters costs as many steps, not their square, on every key typed in it.
        var openRuns: [Int] = []
        var searchedDownTo: [ClosingKind: Int] = [:]
        // The outermost element of the two runs paired last, whose other elements are inside it.
        var pairedRuns: (opening: Int, closing: Int, firstElement: Int)?
        var closing = 0
        while closing < runs.count {
            guard runs[closing].canClose || runs[closing].closesAcrossPunctuation, runs[closing].remaining > 0 else {
                if runs[closing].remaining > 0 { openRuns.append(closing) }
                closing += 1
                continue
            }
            let length = runs[closing].length
            let kind = ClosingKind(character: runs[closing].character, canOpen: runs[closing].canOpen, canClose: runs[closing].canClose,
                                   lengthClass: length < 3 ? length : 3 + length % 3)
            let lowestIndex = searchedDownTo[kind] ?? 0
            var candidate = openRuns.count - 1
            while candidate >= 0, openRuns[candidate] >= lowestIndex, !pairs(runs[openRuns[candidate]], with: runs[closing]) { candidate -= 1 }
            guard candidate >= 0, openRuns[candidate] >= lowestIndex else {
                searchedDownTo[kind] = closing
                openRuns.append(closing)
                closing += 1
                continue
            }
            let opening = openRuns[candidate]
            let delimiterLength = min(runs[opening].remaining, runs[closing].remaining) >= 2 ? 2 : 1
            runs[opening].end -= delimiterLength
            runs[closing].start += delimiterLength
            let elementRange = NSRange(location: runs[opening].end, length: runs[closing].start - runs[opening].end)
            if let paired = pairedRuns, paired.opening == opening, paired.closing == closing {
                for index in paired.firstElement..<elements.count { elements[index].wholeRange = elementRange }
            } else {
                pairedRuns = (opening, closing, elements.count)
            }
            elements.append(Element(range: elementRange, delimiterLength: delimiterLength, wholeRange: elementRange))
            // Runs between the two are text: an element never starts inside another and ends outside it.
            openRuns.removeSubrange((runs[opening].remaining > 0 ? candidate + 1 : candidate)...)
        }
        return elements.sorted { leftElement, rightElement in
            leftElement.delimiterLength != rightElement.delimiterLength
                ? leftElement.delimiterLength > rightElement.delimiterLength : leftElement.range.location < rightElement.range.location
        }
    }

    private static func pairs(_ opening: DelimiterRun, with closing: DelimiterRun) -> Bool {
        guard opening.remaining > 0, opening.character == closing.character else { return false }
        if opening.length == closing.length, opening.opensAcrossPunctuation, closing.closesAcrossPunctuation { return true }
        guard opening.canOpen, closing.canClose else { return false }
        // CommonMark's rule of three, which keeps `*foo**bar*` one italic.
        guard opening.canClose || closing.canOpen, (opening.length + closing.length).isMultiple(of: 3) else { return true }
        return opening.length.isMultiple(of: 3) && closing.length.isMultiple(of: 3)
    }

    private static let asterisk = unichar(UInt8(ascii: "*")), underscore = unichar(UInt8(ascii: "_")), backslash = unichar(UInt8(ascii: "\\"))

    /// Written over an element found before (code, a formula, a link), which is text to the delimiters around it; it stands
    /// for the punctuation those start and end with.
    static let foundElementPlaceholder = unichar(0xFFFC)

    private static func kind(of line: NSString, at location: Int) -> ReadingEmphasisDelimiters.Kind {
        line.character(at: location) == foundElementPlaceholder ? .punctuation : ReadingEmphasisDelimiters.kind(of: line, at: location)
    }

    private static func delimiterRuns(in line: NSString, range: NSRange) -> [DelimiterRun] {
        var runs: [DelimiterRun] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let character = line.character(at: location)
            guard character == asterisk || character == underscore else {
                location += character == backslash ? 2 : 1
                continue
            }
            var end = location
            while end < NSMaxRange(range), line.character(at: end) == character { end += 1 }
            let before = location > range.location ? kind(of: line, at: location - 1) : .whitespace
            let after = end < NSMaxRange(range) ? kind(of: line, at: end) : .whitespace
            let length = end - location
            // Beside a word `_` belongs to the word, as in `file_name` and `my__name`; `*` does not.
            let canOpen = after != .whitespace && (before != .other || character == asterisk && after == .other)
            let canClose = before != .whitespace && (after != .other || character == asterisk && before == .other)
            let isInsideWord = before == .other && after == .other
            let pairsAcrossPunctuation = length == 2 && !(character == underscore && isInsideWord) || length == 1 && character == asterisk
            runs.append(DelimiterRun(character: character, length: length, canOpen: canOpen, canClose: canClose,
                                     opensAcrossPunctuation: pairsAcrossPunctuation && after != .whitespace,
                                     closesAcrossPunctuation: pairsAcrossPunctuation && before != .whitespace, start: location, end: end))
            location = end
        }
        return runs
    }
}
