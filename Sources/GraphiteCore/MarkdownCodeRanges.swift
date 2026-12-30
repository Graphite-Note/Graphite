import Foundation

/// Where code is in Markdown text: fenced blocks and inline code spans. Links and embeds
/// written there are text, not links.
public enum MarkdownCodeRanges {
    private static let backtick = UInt16(UInt8(ascii: "`"))
    private static let backslash = UInt16(UInt8(ascii: "\\"))
    private static let lineBreaks = CharacterSet(charactersIn: "\n\r")

    public static func ranges(in writtenText: NSString) -> [NSRange] {
        // Asked of the string as it is given: most notes have no formula and no comment.
        var text = writtenText.range(of: "$$", options: .literal).location == NSNotFound ? writtenText
            : FormulaFences.hidden(in: writtenText as String) as NSString
        if writtenText.range(of: "%%", options: .literal).location != NSNotFound {
            text = ObsidianComments.hidingUnclosedFences(in: text as String) as NSString
        }
        var ranges: [NSRange] = []
        var fenceStart: Int?
        var tracker = CodeFenceTracker()
        var lineStart = 0
        while lineStart < text.length {
            let lineRange = text.lineRange(for: NSRange(location: lineStart, length: 0))
            let isCode = tracker.isCodeLine(quotedLine: text.substring(with: lineRange))
            if isCode, fenceStart == nil { fenceStart = lineRange.location }
            if !isCode, let start = fenceStart {
                ranges.append(NSRange(location: start, length: lineRange.location - start))
                fenceStart = nil
            }
            lineStart = NSMaxRange(lineRange)
        }
        if let start = fenceStart { ranges.append(NSRange(location: start, length: text.length - start)) }
        ranges += codeSpans(in: text, range: NSRange(location: 0, length: text.length)).map(\.range)
        return ranges
    }

    /// `ranges(in:)` as a set that answers each overlap test with a binary search, for a
    /// pass that asks about many links or markers of one note.
    package static func rangeSet(in text: NSString) -> SortedRangeSet {
        SortedRangeSet(ranges(in: text))
    }

    /// CommonMark code spans within one line: a run of backticks not escaped by a
    /// backslash, closed by the next run of the same length on that line. Inside a span a
    /// backslash is literal, so it cannot escape the closing run. Backticks in a wikilink are its words
    /// (`MarkdownSemantics.wikilinkWords`), not a span.
    static func codeSpans(in text: NSString, range: NSRange) -> [(range: NSRange, delimiterLength: Int)] {
        var spans: [(range: NSRange, delimiterLength: Int)] = []
        var search = CodeSpanSearch(in: text, range: range)
        while let span = search.next() { spans.append(span) }
        guard !spans.isEmpty else { return spans }
        let wikilinkWords = MarkdownSemantics.wikilinkWords(in: text, range: range).intervals
        guard !wikilinkWords.isEmpty else { return spans }
        // Read again, passing over what the links hold: a backtick there pairs with none outside.
        spans = []
        search = CodeSpanSearch(in: text, range: range)
        var linkIndex = 0
        while let span = search.next() {
            while linkIndex < wikilinkWords.count, NSMaxRange(wikilinkWords[linkIndex]) <= span.range.location { linkIndex += 1 }
            if linkIndex < wikilinkWords.count, wikilinkWords[linkIndex].location <= span.range.location {
                search.searchStart = NSMaxRange(wikilinkWords[linkIndex])
            } else {
                spans.append(span)
            }
        }
        return spans
    }

    /// Finds the code spans of a range one at a time, for a reader that passes over some of the text: the markers of a
    /// comment win over a backtick written in it. A wikilink is read as any other text here.
    struct CodeSpanSearch {
        private let text: NSString
        private let end: Int
        /// Where the next span is looked for; moved ahead by a reader that passes over text.
        var searchStart: Int
        /// The end of the line the search is on. Looked for again only once it was passed, so a long line with many code
        /// spans is not read once per span.
        private var spanLimit: Int

        init(in text: NSString, range: NSRange) {
            self.text = text
            end = NSMaxRange(range)
            searchStart = range.location
            spanLimit = range.location
        }

        mutating func next() -> (range: NSRange, delimiterLength: Int)? {
            while let openingStart = nextBacktick(from: searchStart, to: end) {
                if isEscaped(openingStart) {
                    searchStart = openingStart + 1
                    continue
                }
                let openingEnd = backtickRunEnd(from: openingStart, to: end)
                let delimiterLength = openingEnd - openingStart
                if spanLimit < openingEnd {
                    let lineEnd = text.rangeOfCharacter(from: lineBreaks, range: NSRange(location: openingEnd, length: end - openingEnd)).location
                    spanLimit = lineEnd == NSNotFound ? end : lineEnd
                }
                var closingSearchStart = openingEnd
                while let closingStart = nextBacktick(from: closingSearchStart, to: spanLimit) {
                    let runEnd = backtickRunEnd(from: closingStart, to: spanLimit)
                    if runEnd - closingStart == delimiterLength {
                        searchStart = runEnd
                        return (NSRange(location: openingStart, length: runEnd - openingStart), delimiterLength)
                    }
                    closingSearchStart = runEnd
                }
                // An unmatched run is literal text; a shorter run inside it may still open.
                searchStart = openingEnd
            }
            return nil
        }

        private func nextBacktick(from start: Int, to end: Int) -> Int? {
            guard start < end else { return nil }
            let location = text.range(of: "`", options: .literal, range: NSRange(location: start, length: end - start)).location
            return location == NSNotFound ? nil : location
        }

        private func backtickRunEnd(from start: Int, to end: Int) -> Int {
            var runEnd = start
            while runEnd < end && text.character(at: runEnd) == backtick { runEnd += 1 }
            return runEnd
        }

        /// Whether an odd number of backslashes precedes `location`.
        private func isEscaped(_ location: Int) -> Bool {
            var index = location
            while index > 0 && text.character(at: index - 1) == backslash { index -= 1 }
            return (location - index) % 2 == 1
        }
    }
}
