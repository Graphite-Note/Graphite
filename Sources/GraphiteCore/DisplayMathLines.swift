import Foundation

/// Where `$$` display math opens and closes in a run of lines. Reading view blocks, the
/// Markdown prepared for rendering, and Live Preview all ask this one type, so they agree
/// on which lines are math.
///
/// Delimiters pair up in order, as in Obsidian. A line outside math with an odd number of
/// unescaped `$$` opens a block, and inside a block the first line with an odd number
/// closes it. So in `- $$` (a list item) or `The energy is $$`, the `$$` opens a block,
/// and the `$$` line that closes it is never mistaken for a new opener.
public struct DisplayMathLines {
    /// A line outside math that opens a formula continuing on later lines.
    public struct Opening: Equatable, Sendable {
        public let openingLineIndex: Int
        /// UTF-16 offset in the line of the `$$` that opens the block.
        public let delimiterOffset: Int
        /// Whether only indentation and `>` quote markers come before that `$$`. A block
        /// that opens there runs to the end when nothing closes it, as in Obsidian.
        public let isAtLineStart: Bool
        /// The line holding the closing `$$`, or nil when nothing closes the block.
        public let closingLineIndex: Int?
        /// The block's last line: the closing one, else the last of the quote it was opened in, or of the text.
        public let lastLineIndex: Int
    }

    public let lines: [String]
    /// The number of unescaped `$$` on each line, code spans included.
    private let delimiterCounts: [Int]
    /// For each line index, the first line at or after it that would close an open block.
    /// Filled from the end, so a note with many unmatched `$$` does not rescan the rest of
    /// the note for each one.
    private let closingLineIndexFromLine: [Int?]
    /// Whether a block opened in a quote ends with it when nothing closes it there.
    private let endsBlocksWithQuotes: Bool

    private static let dollarSignCodeUnit = UInt16(UInt8(ascii: "$"))
    private static let backslashCodeUnit = UInt16(UInt8(ascii: "\\"))

    /// - Parameter endsBlocksWithQuotes: False for the editor, whose styles (`MarkdownStyleScanner`) follow an open `$$` out
    ///   of its quote.
    public init(_ lines: [String], endsBlocksWithQuotes: Bool = true) {
        self.lines = lines
        self.endsBlocksWithQuotes = endsBlocksWithQuotes
        var counts = [Int](repeating: 0, count: lines.count)
        var closingIndices = [Int?](repeating: nil, count: lines.count + 1)
        for lineIndex in lines.indices.reversed() {
            counts[lineIndex] = Self.delimiterOffsets(in: lines[lineIndex], skippingCodeSpans: false).count
            closingIndices[lineIndex] = Self.closesOpenBlock(delimiterCount: counts[lineIndex]) ? lineIndex : closingIndices[lineIndex + 1]
        }
        delimiterCounts = counts
        closingLineIndexFromLine = closingIndices
    }

    /// The display math block that the line at `lineIndex` opens, when that line is
    /// outside math. A `$$` after other text belongs to its paragraph, so it opens a block
    /// only when a later line of the same paragraph closes it; otherwise it is ordinary
    /// text, as Obsidian shows it.
    public func opening(at lineIndex: Int) -> Opening? {
        guard lines.indices.contains(lineIndex), delimiterCounts[lineIndex] > 0 else { return nil }
        let line = lines[lineIndex]
        let offsets = Self.delimiterOffsets(in: line, skippingCodeSpans: true)
        guard offsets.count % 2 == 1, let delimiterOffset = offsets.last else { return nil }
        let textBefore = (line as NSString).substring(to: delimiterOffset)
        let isAtLineStart = textBefore.allSatisfy { character in character == ">" || character == " " || character == "\t" }
        let closingLineIndex = closingLineIndexFromLine[lineIndex + 1]
        if isAtLineStart {
            var lastLineIndex = closingLineIndex ?? lines.count - 1
            if endsBlocksWithQuotes, textBefore.contains(">") {
                lastLineIndex = self.lastLineIndex(ofQuoteHoldingLineAt: lineIndex, through: lastLineIndex)
            }
            return Opening(openingLineIndex: lineIndex, delimiterOffset: delimiterOffset, isAtLineStart: true,
                           closingLineIndex: closingLineIndex == lastLineIndex ? closingLineIndex : nil, lastLineIndex: lastLineIndex)
        }
        // The lines checked here end at the next line with an odd count, so the ranges of
        // successive openers do not overlap and the checks stay linear in the note.
        guard let closingLineIndex, !lines[(lineIndex + 1)..<closingLineIndex].contains(where: Self.endsParagraph) else { return nil }
        return Opening(openingLineIndex: lineIndex, delimiterOffset: delimiterOffset, isAtLineStart: false, closingLineIndex: closingLineIndex,
                       lastLineIndex: closingLineIndex)
    }

    /// The last line, up to `lastLineIndex`, of the quote that holds the line at `lineIndex`. As where a quote is drawn, text
    /// without a marker right under quoted text belongs to it.
    private func lastLineIndex(ofQuoteHoldingLineAt lineIndex: Int, through lastLineIndex: Int) -> Int {
        func content(ofLineAt index: Int) -> String { lines[index].trimmingCharacters(in: .whitespacesAndNewlines) }
        var quoteLineIndex = lineIndex
        while quoteLineIndex < lastLineIndex {
            let nextLine = content(ofLineAt: quoteLineIndex + 1)
            if !nextLine.hasPrefix(">") {
                let isUnderText = content(ofLineAt: quoteLineIndex).contains { character in character != ">" && character != " " && character != "\t" }
                guard isUnderText, nextLine.hasPrefix("$$") || NoteBlocks.continuesTextLazily(nextLine) else { break }
            }
            quoteLineIndex += 1
        }
        return quoteLineIndex
    }

    /// An empty line or a code fence, which ends a paragraph.
    private static func endsParagraph(_ line: String) -> Bool {
        let unquotedLine = line.drop { character in character == ">" || character == " " || character == "\t" || character == "\r" }
        guard let firstCharacter = unquotedLine.first else { return true }
        guard firstCharacter == "`" || firstCharacter == "~" else { return false }
        return MarkdownFenceSyntax.opening(unquotedLine.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// Whether `line`, inside an open block, closes it: it holds an odd number of unescaped
    /// `$$`. A line ending in `\$$` holds none (an escaped `$`, then a lone `$`), so the block
    /// stays open. Readers that follow display math line by line ask this.
    public static func closesOpenBlock(_ line: String) -> Bool {
        closesOpenBlock(delimiterCount: delimiterOffsets(in: line, skippingCodeSpans: false).count)
    }

    private static func closesOpenBlock(delimiterCount: Int) -> Bool { delimiterCount % 2 == 1 }

    /// Whether `line`, outside a block, opens one with nothing but indentation and quote markers before its `$$`.
    static func opensBlockAtLineStart(_ line: String) -> Bool {
        let offsets = delimiterOffsets(in: line, skippingCodeSpans: true)
        guard offsets.count == 1, let delimiterOffset = offsets.first else { return false }
        return line.utf16.prefix(delimiterOffset).allSatisfy { codeUnit in [0x3E, 0x20, 0x09].contains(codeUnit) }
    }

    /// The line that closes the block which the line at `lineIndex` opens at its start; nil when it opens none, and when
    /// nothing closes it. For readers of headings and list items, which a block's lines (`=` or `- b` alone on one) are not.
    func closingLineIndex(ofBlockOpenedAt lineIndex: Int) -> Int? {
        opening(at: lineIndex).flatMap { opening in opening.isAtLineStart ? opening.closingLineIndex : nil }
    }

    /// UTF-16 offset of the `$$` that closes an open block on `line`: the first one.
    public static func closingDelimiterOffset(in line: String) -> Int? {
        delimiterOffsets(in: line, skippingCodeSpans: false).first
    }

    /// UTF-16 offsets of the unescaped `$$` delimiters in `line`, left to right. `$$$`
    /// holds one delimiter, and `\$$` holds none (an escaped `$` then a lone `$`). With
    /// `skippingCodeSpans`, which applies to text outside math, a `$$` in a backtick code
    /// span is ignored.
    public static func delimiterOffsets(in line: String, skippingCodeSpans: Bool) -> [Int] {
        // Most lines have no `$$`, and a byte search rules them out quickly.
        guard ASCIIMarkerSearch.contains("$$", inLine: line) else { return [] }
        var offsets: [Int] = []
        var precedingBackslashCount = 0
        var unpairedDollarOffset: Int?
        for (offset, codeUnit) in line.utf16.enumerated() {
            if codeUnit == dollarSignCodeUnit {
                if let firstDollarOffset = unpairedDollarOffset {
                    offsets.append(firstDollarOffset)
                    unpairedDollarOffset = nil
                } else if precedingBackslashCount % 2 == 0 {
                    unpairedDollarOffset = offset
                }
                precedingBackslashCount = 0
            } else {
                unpairedDollarOffset = nil
                precedingBackslashCount = codeUnit == backslashCodeUnit ? precedingBackslashCount + 1 : 0
            }
        }
        guard skippingCodeSpans, !offsets.isEmpty, line.contains("`") else { return offsets }
        let source = line as NSString
        let codeRanges = MarkdownCodeRanges.codeSpans(in: source, range: NSRange(location: 0, length: source.length)).map(\.range)
        return offsets.filter { offset in !codeRanges.contains { codeRange in NSLocationInRange(offset, codeRange) } }
    }
}
