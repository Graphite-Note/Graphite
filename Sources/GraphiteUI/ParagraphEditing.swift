/**
 * File: ParagraphEditing.swift
 * ----------------------------
 * Layer: UI
 * Description: Paragraph changes the editor's Paragraph menu makes that `MarkdownEditing` has no command for: removing
 *              heading marks and turning a quote on or off over the selected lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// Paragraph changes `MarkdownEditing` has no command for. Like its commands, each returns
/// one edit that changes only the selected lines and keeps the selection on the same text.
enum ParagraphEditing {
    /// One replacement inside a line, in UTF-16 offsets of the line without its line ending.
    private struct LineChange {
        let range: NSRange
        let replacement: String
    }

    private static let headingMarksPattern = ParagraphEditingPattern.headingMarksPattern.compiled()
    private static let quoteMarkPattern = ParagraphEditingPattern.quoteMarkPattern.compiled()

    /// Makes the selected heading lines plain paragraphs (Obsidian's Body), also in a quote or a callout; other lines
    /// stay as they are. Nil when no selected line is a heading.
    static func removingHeadingMarks(in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        rewritingLines(in: text, selection: selection) { line, _ in
            let quoteLength = MarkdownListSyntax.listLine(line)?.quotePrefix.utf16.count ?? 0
            guard let removal = markRemoval(of: headingMarksPattern, in: (line as NSString).substring(from: quoteLength)) else { return nil }
            return LineChange(range: NSRange(location: quoteLength + removal.range.location, length: removal.range.length), replacement: "")
        }
    }

    /// Puts the selected lines in a quote, or takes them out when every one already is in one.
    /// A blank line between selected paragraphs stays blank, so each paragraph is its own quote.
    static func togglingQuote(in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        let selectedLines = lines(in: lineRange(covering: selection, in: text), of: text)
        let nonBlankLines = selectedLines.filter { line in !isBlank(line.content) }
        let removes = !nonBlankLines.isEmpty && nonBlankLines.allSatisfy { line in markRemoval(of: quoteMarkPattern, in: line.content) != nil }
        return rewritingLines(in: text, selection: selection) { line, lineCount in
            // A lone empty line becomes an empty quote, which the cursor can then type into.
            if isBlank(line), lineCount > 1 { return nil }
            if removes { return markRemoval(of: quoteMarkPattern, in: line) }
            return LineChange(range: NSRange(location: 0, length: 0), replacement: "> ")
        }
    }

    /// The change that removes a line's leading marks, keeping the indentation before them.
    private static func markRemoval(of pattern: NSRegularExpression, in line: String) -> LineChange? {
        guard let match = pattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        let indentationLength = match.range(at: 1).length
        return LineChange(range: NSRange(location: indentationLength, length: match.range.length - indentationLength), replacement: "")
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Applies `change` to each selected line; nil leaves a line as it is. The closure also
    /// gets how many lines are selected. Nil when no line changes.
    private static func rewritingLines(in text: NSString, selection: NSRange, change: (_ line: String, _ lineCount: Int) -> LineChange?) -> MarkdownTextEdit? {
        let linesRange = lineRange(covering: selection, in: text)
        let selectedLines = lines(in: linesRange, of: text)
        var changes: [LineChange] = []
        for line in selectedLines {
            guard let lineChange = change(line.content, selectedLines.count) else { continue }
            changes.append(LineChange(range: NSRange(location: line.location - linesRange.location + lineChange.range.location, length: lineChange.range.length),
                                      replacement: lineChange.replacement))
        }
        guard !changes.isEmpty else { return nil }
        let rewrittenLines = NSMutableString(string: text.substring(with: linesRange))
        for lineChange in changes.reversed() {
            rewrittenLines.replaceCharacters(in: lineChange.range, with: lineChange.replacement)
        }
        /// Where a position of the text lands after the changes; inside removed marks it lands
        /// after what replaced them, and an insertion at it pushes it along.
        func positionAfterChanges(_ position: Int) -> Int {
            var shift = 0
            for lineChange in changes {
                let changeEnd = linesRange.location + NSMaxRange(lineChange.range)
                let changeStart = linesRange.location + lineChange.range.location
                if position >= changeEnd {
                    shift += lineChange.replacement.utf16.count - lineChange.range.length
                } else if position > changeStart {
                    return changeStart + shift + lineChange.replacement.utf16.count
                } else {
                    break
                }
            }
            return position + shift
        }
        let clampedStart = min(max(selection.location, linesRange.location), NSMaxRange(linesRange))
        let clampedEnd = min(max(NSMaxRange(selection), clampedStart), NSMaxRange(linesRange))
        let selectionStart = positionAfterChanges(clampedStart)
        let selectionEnd = positionAfterChanges(clampedEnd)
        return MarkdownTextEdit(range: linesRange, replacement: rewrittenLines as String,
                                selectionAfter: NSRange(location: selectionStart, length: selection.length == 0 ? 0 : max(0, selectionEnd - selectionStart)))
    }

    /// The whole lines the selection touches; a selection that ends just after a line break
    /// does not include the next line.
    private static func lineRange(covering selection: NSRange, in text: NSString) -> NSRange {
        let location = min(max(selection.location, 0), text.length)
        var end = min(max(NSMaxRange(selection), location), text.length)
        if end > location, isLineBreak(text.character(at: end - 1)) { end -= 1 }
        return text.lineRange(for: NSRange(location: location, length: end - location))
    }

    /// The lines of a range of whole lines, each with where it starts; an empty range, such as
    /// the end of a note that ends with a line break, is one empty line.
    private static func lines(in linesRange: NSRange, of text: NSString) -> [(location: Int, content: String)] {
        var selectedLines: [(location: Int, content: String)] = []
        var lineStart = linesRange.location
        while lineStart < NSMaxRange(linesRange) {
            var lineEnd = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: lineStart, length: 0))
            selectedLines.append((lineStart, text.substring(with: NSRange(location: lineStart, length: contentsEnd - lineStart))))
            lineStart = lineEnd
        }
        if selectedLines.isEmpty { selectedLines.append((linesRange.location, "")) }
        return selectedLines
    }

    /// The UTF-16 units that end a line for NSString.
    private static func isLineBreak(_ unit: unichar) -> Bool {
        unit == 10 || unit == 13 || unit == 0x85 || unit == 0x2028 || unit == 0x2029
    }
}

/// The constant patterns of `ParagraphEditing`; `StaticPatternTests` compiles every case.
enum ParagraphEditingPattern: String, StaticPatternSet {
    case headingMarksPattern = #"^( {0,3})#{1,6}(?:[ \t](?=[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t])|[ \t]+|$)"#
    case quoteMarkPattern = "^( {0,3})> ?"
}
