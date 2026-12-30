/**
 * File: ObsidianComments.swift
 * ----------------------------
 * Layer: Core
 * Description: Finds Obsidian's `%%` comments in a note's text, over one line or several, for what is read without them
 *              and for the editor's colors.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation

/// Obsidian's `%%` comments, which the reading view, the outline and sections leave out.
enum ObsidianComments {
    /// Removes Obsidian `%%` comments, markers included. `%%` in code is text.
    static func removingComments(from markdown: String) -> String {
        removing(commentRanges(in: markdown), from: markdown)
    }

    /// Whether the text is comments alone. At the edge of a table's line such a text is part of no cell.
    static func isAll(of text: String) -> Bool {
        containsCommentMarker(text) && removingComments(from: text).allSatisfy(\.isWhitespace)
    }

    /// `markdown` without `ranges`, which are in order and do not overlap.
    static func removing(_ ranges: [NSRange], from markdown: String) -> String {
        guard !ranges.isEmpty else { return markdown }
        let output = NSMutableString(string: markdown)
        for range in ranges.reversed() { output.deleteCharacters(in: range) }
        return output as String
    }

    /// UTF-16 ranges of the `%%` comments in `text`, markers included. A comment may span
    /// lines and hide fences, headings and embeds. Outside a comment, `%%` in fenced code
    /// or a code span is text, such as a printf format or a Jupyter `# %%` cell marker. A
    /// comment that is never closed is left as written.
    static func commentRanges(in writtenMarkdown: String) -> [NSRange] {
        guard containsCommentMarker(writtenMarkdown) else { return [] }
        let markdown = FormulaFences.hidden(in: writtenMarkdown)
        var ranges: [NSRange] = []
        var fenceTracker = CodeFenceTracker()
        var commentStart: Int?
        var lineStart = 0
        for line in markdown.components(separatedBy: "\n") {
            defer { lineStart += line.utf16.count + 1 }
            // Inside a comment a fence is hidden text, so it neither opens nor closes code.
            // A fence in a quote or callout (`> ```) is code too.
            if commentStart == nil, fenceTracker.isCodeLine(quotedLine: line) { continue }
            guard line.utf8.contains(UInt8(ascii: "%")) else { continue }
            for marker in markers(onLine: line as NSString, startsInComment: commentStart != nil) {
                if let start = commentStart {
                    ranges.append(NSRange(location: start, length: lineStart + NSMaxRange(marker) - start))
                    commentStart = nil
                } else {
                    commentStart = lineStart + marker.location
                }
            }
        }
        return ranges
    }

    /// The `%%` of a line outside fenced code that open and close comments, each in turn, given whether the line starts in a
    /// comment. In a code span `%%` opens none, but closes the comment that hides the span.
    private static func markers(onLine line: NSString, startsInComment: Bool) -> [NSRange] {
        let codeRanges = MarkdownCodeRanges.codeSpans(in: line, range: NSRange(location: 0, length: line.length)).map(\.range)
        var markers: [NSRange] = []
        var isInComment = startsInComment
        var searchStart = 0
        while searchStart < line.length {
            let marker = line.range(of: "%%", options: .literal, range: NSRange(location: searchStart, length: line.length - searchStart))
            guard marker.location != NSNotFound else { break }
            searchStart = NSMaxRange(marker)
            guard isInComment || !codeRanges.contains(where: { codeRange in NSLocationInRange(marker.location, codeRange) }) else { continue }
            markers.append(marker)
            isInComment.toggle()
        }
        return markers
    }

    /// `text`, as long as before in characters and in bytes, with the runs of backticks and tildes of a comment that leaves a
    /// code fence open written over: `%%```` … ` ```%%`, whose last line is a fence to a reader that knows no comments, which
    /// made code of the note below it. A comment with whole code blocks stays as written, and so does what only looks like a
    /// comment: a "5%%" in the text and the first `%%` of a code block further down, whose fence is closed after it.
    static func hidingUnclosedFences(in text: String) -> String {
        guard containsCommentMarker(text), text.utf8.contains(where: { byte in byte == UInt8(ascii: "`") || byte == UInt8(ascii: "~") }) else {
            return text
        }
        let source = text as NSString
        var hidden: NSMutableString?
        for comment in commentRanges(inNoteText: text) {
            var fenceTracker = CodeFenceTracker()
            let commentText = source.substring(with: comment)
            var wasInsideFenceBeforeLastLine = false
            for line in commentText.components(separatedBy: "\n") {
                wasInsideFenceBeforeLastLine = fenceTracker.isInsideFence
                _ = fenceTracker.isCodeLine(quotedLine: line)
            }
            guard fenceTracker.isInsideFence,
                  !wasInsideFenceBeforeLastLine || !isClosed(fenceTracker, in: source, after: NSMaxRange(comment)) else { continue }
            let writtenOver = commentText.replacingOccurrences(of: "```", with: "xxx").replacingOccurrences(of: "~~~", with: "xxx")
            if hidden == nil { hidden = NSMutableString(string: text) }
            hidden?.replaceCharacters(in: comment, with: writtenOver)
        }
        return hidden.map { hiddenText in hiddenText as String } ?? text
    }

    /// Whether the fence left open is closed in the lines below `location`.
    private static func isClosed(_ openFence: CodeFenceTracker, in text: NSString, after location: Int) -> Bool {
        var fenceTracker = openFence
        var lineStart = NSMaxRange(text.lineRange(for: NSRange(location: location, length: 0)))
        while lineStart < text.length {
            let line = text.lineRange(for: NSRange(location: lineStart, length: 0))
            _ = fenceTracker.isCodeLine(quotedLine: text.substring(with: line))
            if !fenceTracker.isInsideFence { return true }
            lineStart = NSMaxRange(line)
        }
        return false
    }

    /// The comments taken out of a note's body before it is read for headings, embeds and other blocks: the `%%` comments,
    /// and the HTML comments over several lines. In order, none overlapping another.
    static func rangesHidingBlocks(in body: String) -> [NSRange] {
        let obsidianComments = commentRanges(in: body)
        let htmlComments = HTMLCommentsOverLines.ranges(in: body, outside: obsidianComments)
        return htmlComments.isEmpty ? obsidianComments : SortedRangeSet(obsidianComments + htmlComments).intervals
    }

    /// The comments that hide blocks in the note `text` as Live Preview draws it: the `%%` comments and the HTML comments
    /// over several lines, found after the note's properties. An HTML comment in a quote is not among them: a callout
    /// leaves its own out as it is drawn.
    static func rangesHidingLivePreviewBlocks(inNoteText text: NSString) -> [NSRange] {
        let obsidianComments = commentRanges(inNoteText: text as String)
        guard text.range(of: "<!--", options: .literal).location != NSNotFound else { return obsidianComments }
        let frontmatterLength = FrontmatterLocator.length(in: text)
        let commentsInBody = obsidianComments.map { range in NSRange(location: range.location - frontmatterLength, length: range.length) }
        let htmlComments = HTMLCommentsOverLines.ranges(in: text.substring(from: frontmatterLength), outside: commentsInBody).map { range in
            NSRange(location: range.location + frontmatterLength, length: range.length)
        }.filter { range in MarkdownQuoteSyntax.leadingMarkerCount(before: range.location, in: text) == 0 }
        return htmlComments.isEmpty ? obsidianComments : SortedRangeSet(obsidianComments + htmlComments).intervals
    }

    /// The comments of a whole note. Its properties hold none: a `%%` in one (`discount: 50%%`) is text, and paired with
    /// the first marker of the note's text it hid what stands between them and showed what the comments hide.
    static func commentRanges(inNoteText text: String) -> [NSRange] {
        guard containsCommentMarker(text) else { return [] }
        let source = text as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0 else { return commentRanges(in: text) }
        return commentRanges(in: source.substring(from: frontmatterLength)).map { range in
            NSRange(location: range.location + frontmatterLength, length: range.length)
        }
    }

    /// `commentRanges(inNoteText:)` with the HTML comments, those on one line too: nothing written in them is part of what a
    /// reader sees.
    static func rangesHidingText(inNoteText text: String) -> SortedRangeSet {
        let obsidianComments = commentRanges(inNoteText: text)
        let source = text as NSString
        guard HTMLCommentsOnALine.mayHoldAny(in: source) else { return SortedRangeSet(obsidianComments) }
        let frontmatterLength = FrontmatterLocator.length(in: source)
        let commentsInBody = obsidianComments.map { range in NSRange(location: range.location - frontmatterLength, length: range.length) }
        let commentsOnALine = HTMLCommentsOnALine.ranges(in: source, codeRanges: MarkdownCodeRanges.rangeSet(in: source))
            .filter { range in range.location >= frontmatterLength }
        let commentsOverLines = HTMLCommentsOverLines.ranges(in: source.substring(from: frontmatterLength), outside: commentsInBody).map { range in
            NSRange(location: range.location + frontmatterLength, length: range.length)
        }
        return SortedRangeSet(obsidianComments + commentsOnALine + commentsOverLines)
    }

    /// Whether `markdown` holds `%%` anywhere. Every note is checked on every render, and
    /// most have no comment, so this compares bytes instead of characters.
    private static func containsCommentMarker(_ markdown: String) -> Bool {
        let percentSign = UInt8(ascii: "%")
        var previousByteIsPercentSign = false
        for byte in markdown.utf8 {
            if byte == percentSign, previousByteIsPercentSign { return true }
            previousByteIsPercentSign = byte == percentSign
        }
        return false
    }
}

extension ObsidianComments {
    /// Whether the line after `line` is in a comment. As in Obsidian's editor, one that is not closed goes on to the note's end.
    static func continuesAfter(line: NSString, startsInComment: Bool) -> Bool {
        startsInComment != (markers(onLine: line, startsInComment: startsInComment).count % 2 == 1)
    }

    /// The parts of `range` of a line that are in comments, markers included, for the editor's colors.
    static func styleSpans(onLine line: NSString, range: NSRange, startsInComment: Bool) -> [MarkdownStyleSpan] {
        var spans: [MarkdownStyleSpan] = []
        var commentStart = startsInComment ? 0 : nil
        func endComment(at end: Int) {
            guard let start = commentStart else { return }
            commentStart = nil
            let shownRange = NSIntersectionRange(NSRange(location: start, length: end - start), range)
            if shownRange.length > 0 { spans.append(MarkdownStyleSpan(range: shownRange, style: .comment, inlineElementRange: shownRange)) }
        }
        for marker in markers(onLine: line, startsInComment: startsInComment) {
            if commentStart == nil { commentStart = marker.location } else { endComment(at: NSMaxRange(marker)) }
        }
        endComment(at: line.length)
        return spans
    }
}
