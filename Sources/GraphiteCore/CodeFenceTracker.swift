/**
 * File: CodeFenceTracker.swift
 * ----------------------------
 * Layer: Core
 * Description: Follows fenced code line by line, in a note or in a block quote.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation

/// Follows fenced code line by line, as CommonMark reads fences: a longer fence is not
/// closed by a shorter one, and a fence line indented more than
/// `MarkdownFenceSyntax.maximumIndentation` columns past its container (the content of the
/// list item holding it, or column 0) neither opens nor closes a fence. The tracker follows
/// list items itself, so every reader that walks a note line by line gets the indentation
/// limit by feeding it each line as written.
public struct CodeFenceTracker {
    private var openFence: String?
    /// Past this column, a line inside the open fence is code even when it repeats the fence.
    private var openFenceIndentationLimit = 0
    private var listItems = ListItemContainers()
    /// How many quote markers the open fence is inside of, for `isCodeLine(quotedLine:)`.
    private var openFenceQuoteDepth = 0
    /// How many quote markers the last line had, and the list items around the quotes it is in: a list in a quote ends with
    /// it, and one around it holds nothing of it.
    private var quoteDepth = 0
    private var listItemsAroundQuotes: [(quoteDepth: Int, listItems: ListItemContainers)] = []

    public init() {}

    /// Whether the lines so far left a fence open.
    public var isInsideFence: Bool { openFence != nil }

    /// Where the text of the list item starts that holds the last line read, counted in its quote; 0 outside lists. A line
    /// that starts an item is held by it.
    var containerColumn: Int { listItems.innermostContentColumn }

    /// Whether `line`, as written (indentation included, a line ending allowed), belongs to
    /// fenced code, fences included. Call once per line, in order. Long notes are scanned
    /// this way on every render and keystroke, so the line is read as bytes in place and
    /// trimmed into a new string only when its first visible character is a backtick or tilde.
    public mutating func isCodeLine(untrimmedLine line: some StringProtocol) -> Bool {
        // Most lines start with plain text, which is code only inside a fence: `step(past:)`
        // for `LineStart.plainText`, without reading the line further.
        if let firstByte = line.utf8.first, ListItemContainers.LineStart.startsPlainText(firstByte) {
            guard openFence == nil else { return true }
            // It reaches no list item's content and starts none.
            _ = listItems.containerColumn(of: .plainText)
            return false
        }
        return isCodeLine(line, startingWith: ListItemContainers.LineStart(of: line))
    }

    private mutating func isCodeLine(_ line: some StringProtocol, startingWith lineStart: ListItemContainers.LineStart) -> Bool {
        switch step(past: lineStart) {
        case .answered(let isCode): isCode
        case .fenceCandidate(let lineStart, let containerColumn):
            finishStep(past: lineStart, containerColumn: containerColumn, trimmedLine: line.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// `isCodeLine(untrimmedLine:)` for a walk over lines that may be in a block quote or callout,
    /// which holds fences too (`> ```python`): the quote markers are read off first, and a
    /// fence opened in a quote ends with the quote, at the first line that has fewer markers.
    public mutating func isCodeLine(quotedLine line: String) -> Bool {
        let (depth, content) = MarkdownQuoteSyntax.markersRemoved(from: Substring(line), maximumDepth: openFence == nil ? .max : openFenceQuoteDepth)
        if openFence != nil, depth < openFenceQuoteDepth {
            openFence = nil
            openFenceQuoteDepth = 0
        }
        let wasInsideFence = openFence != nil
        if !wasInsideFence, depth != quoteDepth { enterQuote(ofDepth: depth, on: line) }
        let isCode: Bool
        if depth == 0 {
            isCode = isCodeLine(untrimmedLine: content)
        } else {
            let indentation = MarkdownQuoteSyntax.indentation(of: line, afterMarkers: depth)
            isCode = isCodeLine(content, startingWith: ListItemContainers.LineStart(of: content).indented(by: indentation))
        }
        if !wasInsideFence, openFence != nil { openFenceQuoteDepth = depth }
        return isCode
    }

    private mutating func enterQuote(ofDepth depth: Int, on line: String) {
        if depth > quoteDepth {
            // The quote is in the items whose content its first marker reaches.
            if quoteDepth == 0 { _ = listItems.containerColumn(of: ListItemContainers.LineStart(of: line)) }
            listItemsAroundQuotes.append((quoteDepth, listItems))
            listItems = ListItemContainers()
        }
        while let around = listItemsAroundQuotes.last, around.quoteDepth >= depth {
            listItems = around.listItems
            listItemsAroundQuotes.removeLast()
        }
        quoteDepth = depth
    }

    /// `isCodeLine(untrimmedLine:)` for a line's UTF-8 bytes, for a walk that reads a note as bytes.
    mutating func isCodeLine(utf8Line line: UnsafeBufferPointer<UInt8>) -> Bool {
        switch step(past: ListItemContainers.LineStart(utf8: line)) {
        case .answered(let isCode): isCode
        case .fenceCandidate(let lineStart, let containerColumn):
            finishStep(past: lineStart, containerColumn: containerColumn,
                       trimmedLine: String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private enum LineStep {
        case answered(isCode: Bool)
        /// The line may open or close a fence, which its text decides.
        case fenceCandidate(ListItemContainers.LineStart, containerColumn: Int)
    }

    private mutating func step(past line: ListItemContainers.LineStart) -> LineStep {
        if let openFence {
            // Indented further, or starting with another character, a line is the fence's content.
            guard line.indentation <= openFenceIndentationLimit, line.fenceCharacter == openFence.utf8.first else { return .answered(isCode: true) }
            return .fenceCandidate(line, containerColumn: 0)
        }
        let containerColumn = listItems.containerColumn(of: line)
        if line.mayOpenFenceAfterMarker, let contentColumn = line.listItemContentColumn,
           line.indentation <= containerColumn + MarkdownFenceSyntax.maximumIndentation {
            return .fenceCandidate(line, containerColumn: contentColumn)
        }
        guard line.fenceCharacter != nil, line.indentation <= containerColumn + MarkdownFenceSyntax.maximumIndentation else {
            listItems.openListItem(of: line)
            return .answered(isCode: false)
        }
        return .fenceCandidate(line, containerColumn: containerColumn)
    }

    private mutating func finishStep(past line: ListItemContainers.LineStart, containerColumn: Int, trimmedLine: String) -> Bool {
        if let openFence {
            if MarkdownFenceSyntax.closes(openFence, trimmedLine) { self.openFence = nil }
            return true
        }
        // A list item whose first line opens the fence holds the lines after it too.
        listItems.openListItem(of: line)
        let opening = MarkdownFenceSyntax.opening(trimmedLine) ?? MarkdownFenceSyntax.openingAfterListMarker(trimmedLine, startingWith: line)
        guard let (fence, _) = opening else { return false }
        openFence = fence
        openFenceIndentationLimit = containerColumn + MarkdownFenceSyntax.maximumIndentation
        return true
    }
}
