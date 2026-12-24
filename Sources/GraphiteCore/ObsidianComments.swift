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
    static func commentRanges(in markdown: String) -> [NSRange] {
        guard containsCommentMarker(markdown) else { return [] }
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
            let lineSource = line as NSString
            let codeRanges = MarkdownCodeRanges.codeSpans(in: lineSource, range: NSRange(location: 0, length: lineSource.length)).map(\.range)
            var searchStart = 0
            while searchStart < lineSource.length {
                let marker = lineSource.range(of: "%%", range: NSRange(location: searchStart, length: lineSource.length - searchStart))
                guard marker.location != NSNotFound else { break }
                searchStart = NSMaxRange(marker)
                if let start = commentStart {
                    ranges.append(NSRange(location: start, length: lineStart + NSMaxRange(marker) - start))
                    commentStart = nil
                } else if !codeRanges.contains(where: { codeRange in NSLocationInRange(marker.location, codeRange) }) {
                    commentStart = lineStart + marker.location
                }
            }
        }
        return ranges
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
