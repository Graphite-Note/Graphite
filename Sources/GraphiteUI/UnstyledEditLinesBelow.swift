/**
 * File: UnstyledEditLinesBelow.swift
 * ----------------------------------
 * Layer: UI
 * Description: Whether an edit changes how the lines below its own are styled: code it opens or closes, by a fence, by the
 *              quote or list item a fence is in, or by a line break beside a fence; or a comment, by a `%%`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

extension UnstyledEdit {
    /// Whether lines below the edited ones may be styled differently in `source`, the text after the edits.
    func canChangeLinesBelow(in source: NSString) -> Bool {
        let linesBefore = Self.linesTouched(by: combinedEdit.replacedRange, in: sourceBeforeEdit)
        let linesNow = Self.linesTouched(by: combinedEdit.editedRange, in: source)
        if Self.containsLineAffectingFollowingLines(sourceBeforeEdit, in: linesBefore) || Self.containsLineAffectingFollowingLines(source, in: linesNow)
            || Self.displayMathEffects(sourceBeforeEdit, in: linesBefore) != Self.displayMathEffects(source, in: linesNow) {
            return true
        }
        let textBefore = sourceBeforeEdit.substring(with: linesBefore) as NSString, textNow = source.substring(with: linesNow) as NSString
        if MarkdownStyleScanner.changesCommentBelow(from: textBefore, to: textNow, editedLines: linesNow, in: source) { return true }
        // What the edit wrote inside its lines leaves their quote and list item as they were, as nearly every key does.
        guard Self.lineStarts(in: linesBefore, of: sourceBeforeEdit) != Self.lineStarts(in: linesNow, of: source) else { return false }
        return endsOrTakesUpQuotedCode(from: linesBefore, to: linesNow, in: source) || changesIndentedFence(below: linesNow, in: source)
    }

    /// The lines of `range`, with the line right after it when `range` ends with a line break: taking that break out joined
    /// the line to another, and putting it in made it a line of its own.
    private static func linesTouched(by range: NSRange, in text: NSString) -> NSRange {
        let lines = text.lineRange(for: range)
        guard range.length > 0, NSMaxRange(lines) == NSMaxRange(range), NSMaxRange(lines) < text.length else { return lines }
        return NSUnionRange(lines, text.lineRange(for: NSRange(location: NSMaxRange(lines), length: 0)))
    }

    /// Each line of `lines`, its line break included, from the first to the last; an empty line where the text ends.
    private static func lineTexts(in lines: NSRange, of text: NSString) -> [String] {
        var lineTexts: [String] = []
        var lineStart = lines.location
        repeat {
            let line = text.lineRange(for: NSRange(location: lineStart, length: 0))
            lineTexts.append(text.substring(with: line))
            lineStart = NSMaxRange(line)
        } while lineStart < NSMaxRange(lines)
        return lineTexts
    }

    /// What each line starts with that can put it in a quote or a list item: its indentation and markers.
    private static func lineStarts(in lines: NSRange, of text: NSString) -> [Substring] {
        lineTexts(in: lines, of: text).map { line in
            line.prefix { character in character.isWhitespace || ">-*+.)0123456789".contains(character) }
        }
    }

    /// Code in a quote ends with its quote, so a line taken out of the quote ends it and a line taken in lets it go on:
    /// whether the edited lines do so below a fence of the quote right above them.
    private func endsOrTakesUpQuotedCode(from linesBefore: NSRange, to linesNow: NSRange, in source: NSString) -> Bool {
        func lowestQuoteDepth(in lines: NSRange, of text: NSString) -> Int? {
            Self.lineTexts(in: lines, of: text).map { line in MarkdownQuoteSyntax.markersRemoved(from: line).depth }.min()
        }
        guard lowestQuoteDepth(in: linesBefore, of: sourceBeforeEdit) != lowestQuoteDepth(in: linesNow, of: source) else { return false }
        var quoteStart = linesNow.location
        while quoteStart > 0 {
            let lineAbove = source.lineRange(for: NSRange(location: quoteStart - 1, length: 0))
            let lineText = source.substring(with: lineAbove)
            guard MarkdownQuoteSyntax.markersRemoved(from: lineText).depth > 0 else { return false }
            if MarkdownStyleScanner.lineAffectsFollowingLinesApartFromMath(lineText) { return true }
            quoteStart = lineAbove.location
        }
        return false
    }

    /// A fence indented like code is a fence only in the list item that holds it: whether one of the indented lines right
    /// below the edited ones is in another item than before.
    private func changesIndentedFence(below linesNow: NSRange, in source: NSString) -> Bool {
        var lineStart = NSMaxRange(linesNow)
        while lineStart < source.length {
            let line = source.lineRange(for: NSRange(location: lineStart, length: 0))
            let lineText = source.substring(with: line)
            guard let firstCharacter = MarkdownQuoteSyntax.markersRemoved(from: lineText).content.first ?? lineText.last,
                  firstCharacter.isWhitespace else { return false }
            if MarkdownStyleScanner.lineAffectsFollowingLinesApartFromMath(lineText),
               MarkdownFenceSyntax.containerColumn(ofFenceOnLineAt: lineStart, in: source)
                != MarkdownFenceSyntax.containerColumn(ofFenceOnLineAt: lineStart - combinedEdit.changeInLength, in: sourceBeforeEdit) {
                return true
            }
            lineStart = NSMaxRange(line)
        }
        return false
    }
}
