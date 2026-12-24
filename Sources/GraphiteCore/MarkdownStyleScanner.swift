/**
 * File: MarkdownStyleScanner.swift
 * --------------------------------
 * Layer: Core
 * Description: The line-oriented scanner that finds what the editor styles, and the block state from line to line.
 *
 * Authors: Bahey Shalash
 * Version: 0.19
 * Date: 23/12/2026
 */

import Foundation

/// Presentation roles for Markdown source text. The editor maps roles to fonts and
/// colors; the source bytes are never changed by styling.
public enum MarkdownStyle: Equatable, Hashable, Sendable {
    case heading(level: Int)
    /// Markup that stays visible in every mode, such as `>` and code fences.
    case syntaxMarker
    /// Markup Live Preview hides away from the cursor: `#`, `**`, backticks, link brackets.
    case concealableMarker
    case strong
    case emphasis
    case strikethrough
    case highlight
    /// A highlight's text in the colour of the emoji after its opening `==` (`==🔴text==`), which is part of its marker.
    case coloredHighlight(HighlightColor)
    case inlineCode
    case codeBlock
    case link
    case embed
    case tag
    case math
    case quote
    case calloutTitle
    case listMarker
    case taskMarker
    /// The `#` between a note and its heading in `[[Note#Heading]]`, which Live Preview
    /// shows as "Note > Heading", as Obsidian does.
    case subpathSeparator
    case frontmatter
    case horizontalRule
    /// A footnote reference's label or an inline footnote's text, drawn small and raised.
    case footnote
}

public struct MarkdownStyleSpan: Equatable, Sendable {
    public let range: NSRange
    public let style: MarkdownStyle
    /// The inline element the span is part of, with its markup: the whole `**bold**`
    /// around either `**`, the whole `[[Note|alias]]` around its brackets and its alias.
    /// Nil for a span that belongs to its line instead: a heading's `#`, a list, task or
    /// quote marker, a block's `^id`. Live Preview shows an inline element's markup while
    /// the selection touches the element, and a line's markup while the selection is on it.
    public let inlineElementRange: NSRange?
    /// For a `.codeBlock` line or a code fence (a `.syntaxMarker`), the fenced block it
    /// belongs to, which the editor highlights and draws in a box.
    public let fencedCodeBlock: FencedCodeBlock?

    public init(range: NSRange, style: MarkdownStyle, inlineElementRange: NSRange? = nil, fencedCodeBlock: FencedCodeBlock? = nil) {
        self.range = range
        self.style = style
        self.inlineElementRange = inlineElementRange
        self.fencedCodeBlock = fencedCodeBlock
    }

    /// Whether the span holds something other than the writer's prose, whose words no spelling checker should mark: code,
    /// formulas, tags, frontmatter, block identifiers, and links' targets and addresses. Obsidian's editor skips the same.
    public var isSkippedBySpellingChecker: Bool {
        switch style {
        case .inlineCode, .codeBlock, .math, .tag, .frontmatter, .concealableMarker, .syntaxMarker: true
        // A bare web address is a link that is its whole element; a link with text of its own has its markup around it.
        case .link: range == inlineElementRange
        case .heading, .strong, .emphasis, .strikethrough, .highlight, .coloredHighlight, .embed, .quote, .calloutTitle, .listMarker, .taskMarker,
             .subpathSeparator, .horizontalRule, .footnote: false
        }
    }
}

/// A fenced code block as its lines' spans describe it. It depends only on the text before
/// those lines, as the scanner's block state does.
public struct FencedCodeBlock: Equatable, Sendable {
    /// The first word of the opening fence's info text, as written: `cpp` in ```` ```cpp ````.
    public let language: String
    /// Where the line after the opening fence starts.
    public let codeStart: Int
    /// Quote markers before the opening fence, which every line of the block repeats.
    public let quoteDepth: Int
    /// The run of backticks or tildes that opened the block, which a closing fence repeats.
    public let fence: String
    /// Where the text of the list item holding the block starts, or 0 (`MarkdownFenceSyntax.containerColumn`).
    var containerColumn = 0

    /// Whether `line` closes the block, `trimmedContent` being its text after the block's quote markers. A fence indented
    /// further than one may be is a line of the code.
    func isClosed(by line: String, trimmedContent: String) -> Bool {
        MarkdownFenceSyntax.closes(fence, trimmedContent)
            && MarkdownQuoteSyntax.indentation(of: line, afterMarkers: quoteDepth) <= containerColumn + MarkdownFenceSyntax.maximumIndentation
    }

    /// The block's code: from `codeStart` to the start of its closing fence's line, or to the
    /// end of the text for a block left open. A line with fewer quote markers ends a quoted
    /// block too.
    public func codeRange(in text: NSString) -> NSRange {
        let start = min(codeStart, text.length)
        var lineStart = start
        while lineStart < text.length {
            let lineRange = text.lineRange(for: NSRange(location: lineStart, length: 0))
            let line = text.substring(with: lineRange)
            let (depth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: quoteDepth)
            if depth < quoteDepth || isClosed(by: line, trimmedContent: content) { break }
            lineStart = NSMaxRange(lineRange)
        }
        return NSRange(location: start, length: lineStart - start)
    }

    /// Whether `location` is in the block's code, found without reading every line of the
    /// block: only a closing fence between the code's start and `location` ends it first.
    public func contains(_ location: Int, in text: NSString) -> Bool {
        guard location >= codeStart, location <= text.length else { return false }
        var searchStart = codeStart
        while searchStart < location {
            let found = text.range(of: fence, options: .literal, range: NSRange(location: searchStart, length: location - searchStart))
            guard found.location != NSNotFound else { return true }
            let lineRange = text.lineRange(for: NSRange(location: found.location, length: 0))
            let line = text.substring(with: lineRange)
            let (depth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: quoteDepth)
            if depth == quoteDepth, isClosed(by: line, trimmedContent: content), lineRange.location <= location { return false }
            searchStart = max(NSMaxRange(found), lineRange.location + 1)
        }
        return true
    }
}

/// Multi-line constructs whose content is not ordinary Markdown.
public enum MarkdownBlockContext: Equatable, Sendable {
    case normal, fencedCode, mathBlock, frontmatter
}

/// The scanner's block state at the start of one line of one text. A caller that keeps
/// checkpoints for a text passes the nearest one back, so a lookup far down a long note
/// scans only from there. A checkpoint stays valid while the text before its line is
/// unchanged; the caller discards it otherwise.
public struct MarkdownBlockCheckpoint: Equatable, Sendable {
    public let lineStart: Int
    let state: MarkdownStyleScanner.BlockState
    /// The frontmatter's length when the checkpoint was made. The state after the
    /// frontmatter was scanned from its end, so it is reused only while that end is the same.
    let frontmatterEnd: Int

    public var context: MarkdownBlockContext { state.context }
}

/// See `MarkdownStyleScanner.displayMathEffect(ofLine:)`.
public struct DisplayMathLineEffect: Equatable, Sendable {
    public let opensBlock: Bool
    public let closesBlock: Bool
}

/// A line-oriented scanner for editor styling. It is intentionally tolerant: it styles
/// what Obsidian users type and never needs a whole-document parse per keystroke. Only
/// the block context before the styled lines depends on earlier text, and finding it
/// reads the earlier lines' characters without building strings for ordinary lines.
public enum MarkdownStyleScanner {
    /// The block context in effect at the start of the line containing `location`.
    public static func blockContext(atLineContaining location: Int, in text: NSString) -> MarkdownBlockContext {
        let targetLineStart = text.lineRange(for: NSRange(location: min(location, text.length), length: 0)).location
        return blockState(atLineStart: targetLineStart, in: text, frontmatterEnd: FrontmatterLocator.length(in: text)).context
    }

    /// The checkpoint at `lineStart`, which must start a line, scanning from `checkpoint`
    /// when it lies at or before that line (from the top of the text otherwise).
    public static func blockCheckpoint(atLineStart lineStart: Int, in text: NSString, resumingFrom checkpoint: MarkdownBlockCheckpoint?) -> MarkdownBlockCheckpoint {
        let frontmatterEnd = FrontmatterLocator.length(in: text)
        let state = blockState(atLineStart: lineStart, in: text, frontmatterEnd: frontmatterEnd, resumingFrom: checkpoint)
        return MarkdownBlockCheckpoint(lineStart: lineStart, state: state, frontmatterEnd: frontmatterEnd)
    }

    /// Spans for every line intersecting `range`, extended to whole lines. A paragraph
    /// line just before them and a `---` or `===` line just after them are styled too:
    /// whether such a line underlines the paragraph as a setext heading or draws a rule
    /// depends on its neighbor.
    ///
    /// `checkpoint`, when it lies at or before the line before `range`, spares scanning the
    /// text before it; the spans are the same either way.
    public static func spans(in text: NSString, range: NSRange, resumingFrom checkpoint: MarkdownBlockCheckpoint? = nil) -> [MarkdownStyleSpan] {
        let wholeLines = text.lineRange(for: NSRange(location: min(range.location, text.length), length: min(range.length, text.length - min(range.location, text.length))))
        let frontmatterEnd = FrontmatterLocator.length(in: text)
        var lineStart = wholeLines.location
        var state = BlockState()
        var previousLineIsParagraphText = false
        if lineStart > 0 && lineStart > frontmatterEnd {
            let previousLineRange = text.lineRange(for: NSRange(location: lineStart - 1, length: 0))
            let previousLine = text.substring(with: previousLineRange)
            let previousLineState = blockState(atLineStart: previousLineRange.location, in: text, frontmatterEnd: frontmatterEnd, resumingFrom: checkpoint)
            let previousState = stateForStyling(line: previousLine, previousLineState)
            if previousState.context == .normal && MarkdownHeadingSyntax.isParagraphText(previousLine) {
                lineStart = previousLineRange.location
                state = previousState
            } else {
                state = nextState(after: previousLine, endingAt: NSMaxRange(previousLineRange), in: text, previousState)
            }
        }
        var spans: [MarkdownStyleSpan] = []
        var styledEnd = NSMaxRange(wholeLines)
        var line = text.substring(with: text.lineRange(for: NSRange(location: lineStart, length: 0)))
        repeat {
            let nextLineStart = lineStart + (line as NSString).length
            let nextLine = nextLineStart < text.length ? text.substring(with: text.lineRange(for: NSRange(location: nextLineStart, length: 0))) : nil
            // Only a line followed by a possible underline asks the setext rule.
            let nextLineUnderlineLevel = nextLine.flatMap(MarkdownHeadingSyntax.setextUnderlineLevel)
            if lineStart < frontmatterEnd {
                spans.append(contentsOf: frontmatterSpans(line: line as NSString, lineLocation: lineStart))
                state = BlockState()
                previousLineIsParagraphText = false
            } else {
                state = stateForStyling(line: line, state)
                let setextHeadingLevel = nextLineUnderlineLevel != nil && state.context == .normal
                    ? MarkdownHeadingSyntax.setextHeadingLevel(ofLine: line, nextLine: nextLine) : nil
                let isParagraphText = setextHeadingLevel != nil
                let neighbors = LineNeighbors(isAfterParagraphText: previousLineIsParagraphText, setextHeadingLevel: setextHeadingLevel)
                spans.append(contentsOf: lineSpans(line: line as NSString, lineLocation: lineStart, state: state, neighbors: neighbors, in: text))
                state = nextState(after: line, endingAt: nextLineStart, in: text, state)
                previousLineIsParagraphText = isParagraphText
            }
            lineStart = nextLineStart
            guard let nextLine else { break }
            if lineStart == styledEnd && nextLineUnderlineLevel != nil { styledEnd += (nextLine as NSString).length }
            line = nextLine
        } while lineStart < styledEnd
        return spans
    }

    /// True when editing this line could change how later lines are styled.
    public static func lineAffectsFollowingLines(_ line: String) -> Bool {
        let content = contentWithoutQuoteMarkers(line)
        return startsWithFence(content) || content.hasPrefix("$$") || line.trimmingCharacters(in: .whitespacesAndNewlines) == "---"
    }

    /// Whether `line` opens or closes code or frontmatter, leaving display math to
    /// `displayMathEffect(ofLine:)`.
    public static func lineAffectsFollowingLinesApartFromMath(_ line: String) -> Bool {
        let content = contentWithoutQuoteMarkers(line)
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return startsWithFence(content) || trimmedLine == "---" || trimmedLine == "..."
    }

    private static func startsWithFence(_ content: String) -> Bool {
        content.hasPrefix("```") || content.hasPrefix("~~~") || MarkdownFenceSyntax.openingAfterListMarker(content) != nil
    }

    /// What a line can do to the display math around it: open a block that runs on past it,
    /// or close one that is open. A balanced `$$E=mc^2$$` opens none, so typing inside it
    /// changes no later line while this answer stays the same. Nil for a line with no `$$`.
    public static func displayMathEffect(ofLine line: String) -> DisplayMathLineEffect? {
        guard line.contains("$$") else { return nil }
        let (_, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: .max)
        return DisplayMathLineEffect(opensBlock: opensDisplayMathBlock(content), closesBlock: DisplayMathLines.closesOpenBlock(line))
    }

    // MARK: Block structure

    /// The block state carried from line to line.
    struct BlockState: Equatable, Sendable {
        var context = MarkdownBlockContext.normal
        /// The run of backticks or tildes that opened the current code block.
        var openFence: String?
        /// Quote markers before that opening fence. A line with fewer ends the quote, and
        /// a code block cannot continue lazily past it, so the code block ends too.
        var fenceQuoteDepth = 0
        /// The current code block, for its lines' spans.
        var fencedCodeBlock: FencedCodeBlock?
    }

    private static let dollar = UInt16(UInt8(ascii: "$"))
    private static let backslash = UInt16(UInt8(ascii: "\\"))

    /// The state at `targetLineStart`, after the frontmatter, found without building a
    /// string for every earlier line: only a line whose first visible character (after
    /// quote and list markers) is a fence character or `$` can open or close a block, and only a
    /// line holding `$$` closes display math (`DisplayMathLines.closesOpenBlock`). The
    /// characters are read in chunks, because on the editor's text storage every call goes
    /// through a slow proxy, and a walk line by line would cost each keystroke time in
    /// proportion to the note's length. A code block
    /// inside a quote also ends at a line outside the quote, so it is followed line by line.
    ///
    /// A `checkpoint` at or before `targetLineStart`, made after the same frontmatter,
    /// holds the state at its line, so the walk starts there instead.
    private static func blockState(atLineStart targetLineStart: Int, in text: NSString, frontmatterEnd: Int,
                                   resumingFrom checkpoint: MarkdownBlockCheckpoint? = nil) -> BlockState {
        if targetLineStart < frontmatterEnd { return BlockState(context: .frontmatter) }
        var state = BlockState()
        var lineStart = frontmatterEnd
        if let checkpoint, checkpoint.frontmatterEnd == frontmatterEnd, checkpoint.lineStart >= frontmatterEnd, checkpoint.lineStart <= targetLineStart {
            state = checkpoint.state
            lineStart = checkpoint.lineStart
        }
        while lineStart < targetLineStart {
            let lineRange: NSRange
            if state.context == .fencedCode && state.fenceQuoteDepth > 0 {
                lineRange = text.lineRange(for: NSRange(location: lineStart, length: 0))
            } else {
                let searchedRange = NSRange(location: lineStart, length: targetLineStart - lineStart)
                guard let candidateLineStart = firstLineThatMayChangeState(state, in: text, range: searchedRange) else { break }
                lineRange = text.lineRange(for: NSRange(location: candidateLineStart, length: 0))
            }
            state = nextState(after: text.substring(with: lineRange), endingAt: NSMaxRange(lineRange), in: text, state)
            lineStart = NSMaxRange(lineRange)
        }
        return state
    }

    private static let unitsPerChunk = 4_096
    private static let listMarkerUnits = Set("-*+.)0123456789".utf16)
    private static let greaterThan = UInt16(UInt8(ascii: ">"))
    private static let space = UInt16(UInt8(ascii: " "))
    private static let lineFeed = UInt16(UInt8(ascii: "\n"))
    private static let carriageReturn = UInt16(UInt8(ascii: "\r"))
    /// Next line, line separator and paragraph separator, which also end NSString lines.
    private static let unicodeLineTerminators: [UInt16] = [0x0085, 0x2028, 0x2029]

    /// Where the first line in `range` that may change `state` starts, or nil. `range`
    /// starts at a line start. A cheap, conservative test before building the line's
    /// string; the line's string then decides.
    private static func firstLineThatMayChangeState(_ state: BlockState, in text: NSString, range: NSRange) -> Int? {
        let isMathBlock = state.context == .mathBlock
        let significantUnits: [UInt16] = switch state.context {
        case .normal, .frontmatter: [UInt16(UInt8(ascii: "`")), UInt16(UInt8(ascii: "~")), dollar]
        case .fencedCode: [state.openFence?.first == "~" ? UInt16(UInt8(ascii: "~")) : UInt16(UInt8(ascii: "`"))]
        case .mathBlock: [dollar]
        }
        var chunk = [UInt16](repeating: 0, count: unitsPerChunk)
        var lineStart = range.location
        // A fence may follow a list item's marker, but no line inside a fence is read past one.
        let passesListMarkers = state.context != .fencedCode
        // Outside display math: whether the line holds only indentation, quote and list markers so far.
        var lineIsIndentationSoFar = true
        // In display math: whether the previous character on the line is `$`.
        var previousIsDollar = false
        var chunkStart = range.location
        while chunkStart < NSMaxRange(range) {
            let chunkLength = min(unitsPerChunk, NSMaxRange(range) - chunkStart)
            text.getCharacters(&chunk, range: NSRange(location: chunkStart, length: chunkLength))
            for offset in 0..<chunkLength {
                let unit = chunk[offset]
                if unit == lineFeed || unit == carriageReturn || unicodeLineTerminators.contains(unit) {
                    lineStart = chunkStart + offset + 1
                    lineIsIndentationSoFar = true
                    previousIsDollar = false
                } else if isMathBlock {
                    if unit == dollar && previousIsDollar { return lineStart }
                    previousIsDollar = unit == dollar
                } else if lineIsIndentationSoFar {
                    if significantUnits.contains(unit) { return lineStart }
                    lineIsIndentationSoFar = unit == greaterThan || isWhitespaceOrNewline(unit) || (passesListMarkers && listMarkerUnits.contains(unit))
                }
            }
            chunkStart += chunkLength
        }
        return nil
    }

    private static let whitespaceAndNewlineCharacters = CharacterSet.whitespacesAndNewlines

    private static func isWhitespaceOrNewline(_ unit: UInt16) -> Bool {
        if unit == space { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return whitespaceAndNewlineCharacters.contains(scalar)
    }

    /// The state that styles `line`: a quoted code block ends at a line outside its quote.
    private static func stateForStyling(line: String, _ state: BlockState) -> BlockState {
        guard state.context == .fencedCode,
              MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: state.fenceQuoteDepth).depth < state.fenceQuoteDepth else { return state }
        return BlockState()
    }

    /// The state after `line`, which ends (line break included) at `lineEnd` in `text`.
    static func nextState(after line: String, endingAt lineEnd: Int, in text: NSString, _ state: BlockState) -> BlockState {
        switch state.context {
        case .fencedCode:
            let (depth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: state.fenceQuoteDepth)
            // Leaving the quote ends the code block, and the line is read afresh.
            if depth < state.fenceQuoteDepth { return nextState(after: line, endingAt: lineEnd, in: text, BlockState()) }
            guard let codeBlock = state.fencedCodeBlock, !codeBlock.isClosed(by: line, trimmedContent: content) else { return BlockState() }
            return state
        case .mathBlock:
            return DisplayMathLines.closesOpenBlock(line) ? BlockState() : state
        case .normal, .frontmatter:
            let (depth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: .max)
            let lineStart = lineEnd - (line as NSString).length
            if let (fence, info) = fenceOpening(content, ofLine: line, startingAt: lineStart, quoteDepth: depth, in: text) {
                let containerColumn = MarkdownFenceSyntax.containerColumn(ofFenceOn: line, startingAt: lineStart, quoteDepth: depth, in: text)
                let codeBlock = FencedCodeBlock(language: MarkdownFenceSyntax.language(ofInfo: info), codeStart: lineEnd, quoteDepth: depth, fence: fence,
                                                containerColumn: containerColumn)
                return BlockState(context: .fencedCode, openFence: fence, fenceQuoteDepth: depth, fencedCodeBlock: codeBlock)
            }
            if opensDisplayMathBlock(content) { return BlockState(context: .mathBlock) }
            return BlockState()
        }
    }

    /// The fence that `content`, the text of `line` (which starts at `lineStart` in `text`)
    /// after its quote markers, opens, within the indentation limit of its list item
    /// (`ListItemContainers.allowsFence`), as `CodeFenceTracker` reads fences.
    private static func fenceOpening(_ content: String, ofLine line: String, startingAt lineStart: Int, quoteDepth: Int,
                                     in text: NSString) -> (fence: String, info: String)? {
        guard let opening = MarkdownFenceSyntax.opening(content) ?? MarkdownFenceSyntax.openingAfterListMarker(content),
              ListItemContainers.allowsFence(on: line, startingAt: lineStart, quoteDepth: quoteDepth, in: text) else { return nil }
        return opening
    }

    /// Whether a line starting with `$$` leaves display math open: its unescaped `$$`
    /// delimiters are odd in number. `$$E=mc^2$$ where…` opens and closes on its line.
    static func opensDisplayMathBlock(_ content: String) -> Bool {
        content.hasPrefix("$$") && displayMathDelimiterCount(in: content) % 2 == 1
    }

    /// Unescaped `$$` pairs in `line`, counted left to right without overlap.
    static func displayMathDelimiterCount(in line: String) -> Int {
        let units = Array(line.utf16)
        var count = 0
        var index = 0
        while index < units.count {
            if units[index] == backslash {
                index += 2
            } else if units[index] == dollar && index + 1 < units.count && units[index + 1] == dollar {
                count += 1
                index += 2
            } else {
                index += 1
            }
        }
        return count
    }

    /// A line that is a whole display formula, such as `$$f = x$$`.
    private static func isSingleLineMathBlock(_ content: String) -> Bool {
        content.count > 4 && content.hasPrefix("$$") && content.hasSuffix("$$") && displayMathDelimiterCount(in: content) == 2
    }

    /// Line content after blockquote and callout markers, used for block detection.
    private static func contentWithoutQuoteMarkers(_ line: String) -> String {
        MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: .max).content
    }

    // MARK: Line styling

    /// What the lines around a line decide about it.
    private struct LineNeighbors {
        /// The previous line is paragraph text, so a `---` or `===` line underlines it.
        let isAfterParagraphText: Bool
        /// The next line underlines this one as a heading of this level.
        let setextHeadingLevel: Int?
    }

    private static func frontmatterSpans(line: NSString, lineLocation: Int) -> [MarkdownStyleSpan] {
        let contentLength = lengthWithoutLineEnding(line)
        guard contentLength > 0 else { return [] }
        return [MarkdownStyleSpan(range: NSRange(location: lineLocation, length: contentLength), style: .frontmatter)]
    }

    private static func lineSpans(line: NSString, lineLocation: Int, state: BlockState, neighbors: LineNeighbors, in text: NSString) -> [MarkdownStyleSpan] {
        let contentLength = lengthWithoutLineEnding(line)
        if contentLength == 0, state.context == .fencedCode, let codeBlock = state.fencedCodeBlock {
            // An empty span still tells the editor the blank line is part of the block's code.
            return [MarkdownStyleSpan(range: NSRange(location: lineLocation, length: 0), style: .codeBlock, fencedCodeBlock: codeBlock)]
        }
        guard contentLength > 0 else { return [] }
        let lineContent = NSRange(location: 0, length: contentLength)
        func span(_ range: NSRange, _ style: MarkdownStyle, inlineElementRange: NSRange? = nil) -> MarkdownStyleSpan {
            MarkdownStyleSpan(range: NSRange(location: lineLocation + range.location, length: range.length), style: style,
                              inlineElementRange: inlineElementRange.map { elementRange in NSRange(location: lineLocation + elementRange.location, length: elementRange.length) })
        }
        let trimmedLine = line.substring(with: lineContent).trimmingCharacters(in: .whitespaces)
        let (quoteDepth, content) = MarkdownQuoteSyntax.markersAndTrimmedContent(of: trimmedLine, maximumDepth: .max)
        switch state.context {
        case .frontmatter:
            return [span(lineContent, .frontmatter)]
        case .fencedCode:
            let fenceContent = MarkdownQuoteSyntax.markersAndTrimmedContent(of: trimmedLine, maximumDepth: state.fenceQuoteDepth).content
            let isClosingFence = state.fencedCodeBlock?.isClosed(by: line as String, trimmedContent: fenceContent) ?? false
            if isClosingFence {
                return [MarkdownStyleSpan(range: NSRange(location: lineLocation, length: contentLength), style: .syntaxMarker, fencedCodeBlock: state.fencedCodeBlock)]
            }
            return [MarkdownStyleSpan(range: NSRange(location: lineLocation, length: contentLength), style: .codeBlock, fencedCodeBlock: state.fencedCodeBlock)]
        case .mathBlock:
            return [span(lineContent, .math)]
        case .normal:
            if let (fence, info) = fenceOpening(content, ofLine: line as String, startingAt: lineLocation, quoteDepth: quoteDepth, in: text) {
                let containerColumn = MarkdownFenceSyntax.containerColumn(ofFenceOn: line as String, startingAt: lineLocation, quoteDepth: quoteDepth, in: text)
                let codeBlock = FencedCodeBlock(language: MarkdownFenceSyntax.language(ofInfo: info), codeStart: lineLocation + line.length,
                                                quoteDepth: quoteDepth, fence: fence, containerColumn: containerColumn)
                return [MarkdownStyleSpan(range: NSRange(location: lineLocation, length: contentLength), style: .syntaxMarker, fencedCodeBlock: codeBlock)]
            }
            if opensDisplayMathBlock(content) || isSingleLineMathBlock(content) { return [span(lineContent, .math)] }
        }
        var spans: [MarkdownStyleSpan] = []
        var cursor = 0
        // Blockquote and callout markers.
        if let quoteMatch = Patterns.quotePrefix.firstMatch(in: line as String, range: lineContent) {
            spans.append(span(quoteMatch.range, .syntaxMarker))
            spans.append(span(NSRange(location: NSMaxRange(quoteMatch.range), length: contentLength - NSMaxRange(quoteMatch.range)), .quote))
            cursor = NSMaxRange(quoteMatch.range)
            // A callout's type comes right after the quote marker, as in Obsidian.
            if let calloutMatch = Patterns.calloutTitle.firstMatch(in: line as String, options: .anchored, range: NSRange(location: cursor, length: contentLength - cursor)) {
                spans.append(span(calloutMatch.range, .calloutTitle))
            }
        }
        let remainder = NSRange(location: cursor, length: contentLength - cursor)
        if cursor == 0 && neighbors.isAfterParagraphText && MarkdownHeadingSyntax.setextUnderlineLevel(line.substring(with: lineContent)) != nil {
            return [span(lineContent, .syntaxMarker)]
        }
        if MarkdownListSyntax.isThematicBreak(in: line, range: remainder) {
            return spans + [span(remainder, .horizontalRule)]
        }
        // A heading is styled once a space follows its `#` run, so a `#` typed alone stays text.
        if let headingMarker = MarkdownHeadingSyntax.atxMarker(in: line, range: remainder), headingMarker.spacing.length > 0 {
            let markerRange = NSRange(location: headingMarker.hashes.location, length: NSMaxRange(headingMarker.spacing) - headingMarker.hashes.location)
            let level = headingMarker.hashes.length
            // The heading span includes the marker so both share the heading size; the
            // marker span that follows only dims it.
            spans.append(span(NSRange(location: markerRange.location, length: NSMaxRange(remainder) - markerRange.location), .heading(level: level)))
            spans.append(span(markerRange, .concealableMarker))
            cursor = NSMaxRange(markerRange)
        } else if cursor == 0, let level = neighbors.setextHeadingLevel {
            spans.append(span(remainder, .heading(level: level)))
        } else if MarkdownListSyntax.listMarker(in: line, range: remainder) != nil,
                  let listLine = MarkdownListSyntax.listLineRanges(in: line, range: remainder), listLine.isListItem, listLine.spacing.length > 0 {
            // The hand-written marker test turns most lines away before the full pattern runs.
            // A marker is styled once a space follows it, as Return continues the item only then.
            let markers = listMarkerSpans(of: listLine, in: line, contentLength: contentLength)
            spans.append(contentsOf: markers.spans.map { markerSpan in span(markerSpan.range, markerSpan.style) })
            cursor = markers.textStart
        }
        spans.append(contentsOf: inlineSpans(line: line, range: NSRange(location: cursor, length: contentLength - cursor)).map { inlineSpan in
            span(inlineSpan.range, inlineSpan.style, inlineElementRange: inlineSpan.inlineElementRange)
        })
        return spans
    }

    /// The list item's marker and checkbox, in the line's own positions, and where its text
    /// starts. An item that starts with another marker holds a list of its own on the same
    /// line, as CommonMark reads `- - x`: each marker is styled as one, as Reading view draws
    /// the nested item, and a checkbox belongs to the innermost item.
    private static func listMarkerSpans(of listLine: MarkdownListSyntax.ListLineRanges, in line: NSString,
                                        contentLength: Int) -> (spans: [MarkdownStyleSpan], textStart: Int) {
        var spans: [MarkdownStyleSpan] = []
        var item = listLine
        while true {
            spans.append(MarkdownStyleSpan(range: item.marker, style: .listMarker))
            if let checkbox = item.checkbox, let taskStatus = item.taskStatus {
                spans.append(MarkdownStyleSpan(range: NSRange(location: checkbox.location, length: NSMaxRange(taskStatus) + 1 - checkbox.location), style: .taskMarker))
                return (spans, NSMaxRange(checkbox))
            }
            let afterSpacing = NSMaxRange(item.spacing)
            guard let nested = MarkdownListSyntax.listLineRanges(in: line, range: NSRange(location: afterSpacing, length: contentLength - afterSpacing)),
                  nested.isListItem, nested.quotePrefix.length == 0, nested.indentation.length == 0, nested.spacing.length > 0 else {
                return (spans, NSMaxRange(item.marker) + 1)
            }
            item = nested
        }
    }

    /// Stands in for a code span, formula, footnote or link while emphasis is looked for:
    /// neither a space, a word character nor a delimiter, like the punctuation those start
    /// and end with.
    private static let claimedTextPlaceholder = "\u{FFFC}"
    private static let emphasisDelimiters = CharacterSet(charactersIn: "*_~=")

    /// Inline constructs in priority order; code and math hide everything inside them.
    /// Each span carries the range of its whole element. A block's `^id` and a footnote
    /// definition's label belong to their line.
    private static func inlineSpans(line: NSString, range: NSRange) -> [MarkdownStyleSpan] {
        guard range.length > 0 else { return [] }
        var spans: [MarkdownStyleSpan] = []
        // Claimed in priority order, each new match tested by a binary search.
        var claimedRanges = SortedRangeSet()
        func isUnclaimed(_ candidate: NSRange) -> Bool { !claimedRanges.intersects(candidate) }
        func add(_ spanRange: NSRange, _ style: MarkdownStyle, in elementRange: NSRange) {
            spans.append(MarkdownStyleSpan(range: spanRange, style: style, inlineElementRange: elementRange))
        }
        func addDelimited(_ whole: NSRange, style: MarkdownStyle, delimiterLength: Int, in elementRange: NSRange? = nil) {
            let elementRange = elementRange ?? whole
            add(NSRange(location: whole.location, length: delimiterLength), .concealableMarker, in: elementRange)
            add(NSRange(location: whole.location + delimiterLength, length: whole.length - 2 * delimiterLength), style, in: elementRange)
            add(NSRange(location: NSMaxRange(whole) - delimiterLength, length: delimiterLength), .concealableMarker, in: elementRange)
        }
        let lineString = line as String
        // Each pattern below needs an ASCII character most lines lack (`[`, `$`, `*`, `#`…): one read of the line says
        // which patterns can match, and the others are not run.
        let characters = InlineMarkerCharacters(in: line, range: range)
        for codeSpan in MarkdownCodeRanges.codeSpans(in: line, range: range) {
            addDelimited(codeSpan.range, style: .inlineCode, delimiterLength: codeSpan.delimiterLength)
            claimedRanges.insert(codeSpan.range)
        }
        // A block's `^id` at the end of its line hides away from the cursor, as in Obsidian.
        for match in characters.matches(Patterns.blockIdentifier, needing: "^", in: lineString, range: range) where isUnclaimed(match.range) {
            spans.append(MarkdownStyleSpan(range: match.range, style: .concealableMarker))
            claimedRanges.insert(match.range)
        }
        for match in characters.matches(Patterns.inlineDisplayMath, needing: "$", in: lineString, range: range) where isUnclaimed(match.range) {
            add(match.range, .math, in: match.range)
            claimedRanges.insert(match.range)
        }
        for formula in characters.contains("$") ? MarkdownInlineMathSyntax.formulas(in: lineString, range: range) : [] where isUnclaimed(formula.range) {
            add(formula.range, .math, in: formula.range)
            claimedRanges.insert(formula.range)
        }
        // A footnote definition's `[^label]:` at the start of its line reads as a label.
        for match in characters.matches(Patterns.footnoteDefinition, needing: "^", in: lineString, range: range) where isUnclaimed(match.range) {
            spans.append(MarkdownStyleSpan(range: match.range, style: .syntaxMarker))
            claimedRanges.insert(match.range)
        }
        // `[^label]` and `^[text]` show their label or text, small and raised.
        for pattern in [Footnotes.referencePattern, Footnotes.inlinePattern] {
            for match in characters.matches(pattern, needing: "^", in: lineString, range: range) where isUnclaimed(match.range) {
                let content = match.range(at: 1)
                add(NSRange(location: match.range.location, length: content.location - match.range.location), .concealableMarker, in: match.range)
                add(content, .footnote, in: match.range)
                add(NSRange(location: NSMaxRange(content), length: NSMaxRange(match.range) - NSMaxRange(content)), .concealableMarker, in: match.range)
                claimedRanges.insert(match.range)
            }
        }
        for match in characters.matches(Patterns.wikilink, needing: "[", in: lineString, range: range) where isUnclaimed(match.range) {
            let isEmbed = match.range(at: 1).length > 0
            let openingLength = isEmbed ? 3 : 2
            let contentRange = NSRange(location: match.range.location + openingLength, length: match.range.length - openingLength - 2)
            let aliasSeparator = line.range(of: "|", range: contentRange)
            let subpathSeparator = line.range(of: "#", range: contentRange)
            if !isEmbed && aliasSeparator.location != NSNotFound {
                // `[[target|alias]]` reads as "alias": the target is markup like the brackets.
                add(NSRange(location: match.range.location, length: NSMaxRange(aliasSeparator) - match.range.location), .concealableMarker, in: match.range)
                add(NSRange(location: NSMaxRange(aliasSeparator), length: NSMaxRange(contentRange) - NSMaxRange(aliasSeparator)), .link, in: match.range)
            } else if !isEmbed && line.substring(with: contentRange).hasPrefix("#") {
                // `[[#Heading]]` reads as "Heading", as in Obsidian.
                add(NSRange(location: match.range.location, length: openingLength + 1), .concealableMarker, in: match.range)
                add(NSRange(location: contentRange.location + 1, length: contentRange.length - 1), .link, in: match.range)
            } else if !isEmbed && subpathSeparator.location != NSNotFound {
                add(NSRange(location: match.range.location, length: openingLength), .concealableMarker, in: match.range)
                add(NSRange(location: contentRange.location, length: subpathSeparator.location - contentRange.location), .link, in: match.range)
                add(subpathSeparator, .subpathSeparator, in: match.range)
                add(NSRange(location: NSMaxRange(subpathSeparator), length: NSMaxRange(contentRange) - NSMaxRange(subpathSeparator)), .link, in: match.range)
            } else {
                add(NSRange(location: match.range.location, length: openingLength), .concealableMarker, in: match.range)
                add(contentRange, isEmbed ? .embed : .link, in: match.range)
            }
            // A heading's formulas are drawn over the link's own spans, and show their source with the whole link.
            let formulaRanges = isEmbed || !characters.contains("$") ? [] : HeadingLinkFormulas.ranges(inLinkContent: contentRange, of: line)
            for formulaRange in formulaRanges { add(formulaRange, .math, in: match.range) }
            add(NSRange(location: NSMaxRange(match.range) - 2, length: 2), .concealableMarker, in: match.range)
            claimedRanges.insert(match.range)
        }
        // A link's text may hold code, formulas and emphasis of its own.
        var styledLabels: [(range: NSRange, claimedRanges: [NSRange])] = []
        for match in characters.matches(Patterns.markdownLink, needing: "[", in: lineString, range: range) {
            let isEmbed = match.range(at: 1).length > 0
            let labelRange = match.range(at: 2)
            let claimedInLabel = isUnclaimed(match.range) ? []
                : claimedRanges.intervals.filter { claimedRange in NSIntersectionRange(claimedRange, match.range).length > 0 }
            guard claimedInLabel.allSatisfy({ claimedRange in !isEmbed && NSIntersectionRange(claimedRange, labelRange) == claimedRange }) else { continue }
            add(NSRange(location: match.range.location, length: labelRange.location - match.range.location), .concealableMarker, in: match.range)
            if claimedInLabel.isEmpty {
                add(labelRange, isEmbed ? .embed : .link, in: match.range)
            } else {
                // Before the spans of what it holds, which are drawn over the link's colour.
                spans.insert(MarkdownStyleSpan(range: labelRange, style: .link, inlineElementRange: match.range), at: 0)
            }
            if !isEmbed { styledLabels.append((labelRange, claimedInLabel)) }
            add(NSRange(location: NSMaxRange(labelRange), length: NSMaxRange(match.range) - NSMaxRange(labelRange)), .concealableMarker, in: match.range)
            claimedRanges.insert(match.range)
        }
        // A bare web address is a link, as the reading view shows it; its `_`, `*` and `#`
        // are part of the address, not emphasis or a tag.
        for address in WebAddressSyntax.addresses(in: line, range: range) where isUnclaimed(address.range) {
            add(address.range, .link, in: address.range)
            claimedRanges.insert(address.range)
        }
        // Emphasis can hold any of the elements above (`**bold with a [[link]]**`), and a
        // delimiter inside one is that element's text. With each element replaced by
        // placeholders of the same length, a match can only contain elements whole.
        // An HTML tag's attributes are the tag's text too: `<a title="2*3*4">` holds no emphasis, nor a `#ccc` a tag.
        let htmlTagRanges = !characters.contains("<") ? SortedRangeSet()
            : SortedRangeSet(Patterns.htmlTag.matches(in: lineString, range: range).map(\.range)
                .filter { tagRange in isUnclaimed(NSRange(location: tagRange.location, length: 1)) })
        var emphasisSource = line
        if !claimedRanges.isEmpty || !htmlTagRanges.isEmpty {
            let placeholderLine = NSMutableString(string: lineString)
            for claimedRange in claimedRanges.intervals + htmlTagRanges.intervals {
                placeholderLine.replaceCharacters(in: claimedRange, with: String(repeating: claimedTextPlaceholder, count: claimedRange.length))
            }
            emphasisSource = placeholderLine
        }
        func addEmphasis(in source: NSString, range: NSRange) {
            if characters.contains("*") || characters.contains("_") {
                for element in MarkdownEmphasisSyntax.elements(in: source, range: range) {
                    addDelimited(element.range, style: element.delimiterLength == 2 ? .strong : .emphasis, delimiterLength: element.delimiterLength,
                                 in: element.wholeRange)
                }
            }
            for match in characters.matches(Patterns.strikethrough, needing: "~", in: source as String, range: range) {
                addDelimited(match.range, style: .strikethrough, delimiterLength: 2)
            }
            for match in characters.matches(Patterns.highlight, needing: "=", in: source as String, range: range) {
                spans.append(contentsOf: highlightSpans(match.range, in: line))
            }
        }
        addEmphasis(in: emphasisSource, range: range)
        for label in styledLabels where line.rangeOfCharacter(from: emphasisDelimiters, options: .literal, range: label.range).location != NSNotFound {
            guard !label.claimedRanges.isEmpty else { addEmphasis(in: line, range: label.range); continue }
            let labelLine = NSMutableString(string: lineString)
            for claimedRange in label.claimedRanges {
                labelLine.replaceCharacters(in: claimedRange, with: String(repeating: claimedTextPlaceholder, count: claimedRange.length))
            }
            addEmphasis(in: labelLine, range: label.range)
        }
        let tagMatches = characters.matches(TagSyntax.pattern, needing: "#", in: lineString, range: range)
        for match in tagMatches where isUnclaimed(match.range) && !htmlTagRanges.intersects(match.range) {
            add(match.range, .tag, in: match.range)
        }
        // `\*` reads as a star: only the backslash is markup.
        if characters.contains("\\") {
            for match in Patterns.backslashEscape.matches(in: lineString, range: range) where isUnclaimed(match.range) {
                add(NSRange(location: match.range.location, length: 1), .concealableMarker, in: match.range)
            }
        }
        return spans
    }

    /// The ASCII characters of a line's range, read once, so a pattern that needs one of them is run only on a line
    /// that has it. Each pattern given a character here matches only text holding that character literally.
    private struct InlineMarkerCharacters {
        private var charactersBelow64: UInt64 = 0
        private var characters64To127: UInt64 = 0

        init(in line: NSString, range: NSRange) {
            var lowBits: UInt64 = 0
            var highBits: UInt64 = 0
            withUnsafeTemporaryAllocation(of: unichar.self, capacity: range.length) { units in
                line.getCharacters(units.baseAddress!, range: range)
                for unit in units where unit < 128 {
                    if unit < 64 { lowBits |= 1 << UInt64(unit) } else { highBits |= 1 << UInt64(unit - 64) }
                }
            }
            charactersBelow64 = lowBits
            characters64To127 = highBits
        }

        func contains(_ character: Unicode.Scalar) -> Bool {
            let code = character.value
            guard code < 128 else { return true }
            return code < 64 ? charactersBelow64 & (1 << UInt64(code)) != 0 : characters64To127 & (1 << UInt64(code - 64)) != 0
        }

        /// The pattern's matches, none when the line lacks `character`, which every match of the pattern holds.
        func matches(_ pattern: NSRegularExpression, needing character: Unicode.Scalar, in text: String, range: NSRange) -> [NSTextCheckingResult] {
            contains(character) ? pattern.matches(in: text, range: range) : []
        }
    }

    /// A highlight's markers and text. In `==🔴text==` the emoji goes with the opening `==`, which Live Preview hides with
    /// it, and the text after it takes the emoji's colour (`HighlightColor`).
    private static func highlightSpans(_ whole: NSRange, in line: NSString) -> [MarkdownStyleSpan] {
        let contentStart = whole.location + 2, contentEnd = NSMaxRange(whole) - 2
        let emoji = HighlightColor.emoji(at: contentStart, in: line).flatMap { emoji in contentStart + emoji.length < contentEnd ? emoji : nil }
        let textStart = contentStart + (emoji?.length ?? 0)
        let textStyle: MarkdownStyle = emoji.map { emoji in .coloredHighlight(emoji.color) } ?? .highlight
        return [
            MarkdownStyleSpan(range: NSRange(location: whole.location, length: textStart - whole.location), style: .concealableMarker, inlineElementRange: whole),
            MarkdownStyleSpan(range: NSRange(location: textStart, length: contentEnd - textStart), style: textStyle, inlineElementRange: whole),
            MarkdownStyleSpan(range: NSRange(location: contentEnd, length: 2), style: .concealableMarker, inlineElementRange: whole),
        ]
    }

    private static func lengthWithoutLineEnding(_ line: NSString) -> Int {
        var length = line.length
        while length > 0, let scalar = Unicode.Scalar(line.character(at: length - 1)), CharacterSet.newlines.contains(scalar) { length -= 1 }
        return length
    }

    /// Each compiled once, on first use.
    private enum Patterns {
        static let quotePrefix = MarkdownStyleScannerPattern.quotePrefix.compiled()
        static let calloutTitle = MarkdownStyleScannerPattern.calloutTitle.compiled()
        static let blockIdentifier = MarkdownStyleScannerPattern.blockIdentifier.compiled()
        /// `$$…$$` inside a line, as Obsidian renders it.
        static let inlineDisplayMath = MarkdownStyleScannerPattern.inlineDisplayMath.compiled()
        static let wikilink = MarkdownStyleScannerPattern.wikilink.compiled()
        static let footnoteDefinition = MarkdownStyleScannerPattern.footnoteDefinition.compiled()
        /// The destination may hold one level of balanced parentheses, as Wikipedia URLs do.
        static let markdownLink = MarkdownStyleScannerPattern.markdownLink.compiled()
        static let strikethrough = MarkdownStyleScannerPattern.strikethrough.compiled()
        static let highlight = MarkdownStyleScannerPattern.highlight.compiled()
        static let backslashEscape = MarkdownStyleScannerPattern.backslashEscape.compiled()
        static let htmlTag = MarkdownStyleScannerPattern.htmlTag.compiled()
    }
}

/// The constant patterns of `MarkdownStyleScanner`; `StaticPatternTests` compiles every case.
enum MarkdownStyleScannerPattern: String, StaticPatternSet {
    case quotePrefix = #"^\s*(?:>\s?)+"#
    case calloutTitle = #"\[![^\[\]|]*[^\[\]|\s][^\[\]|]*(?:\|[^\]]*)?\](?!\()[+-]?"#
    case blockIdentifier = #"(?<=[ \t])\^[A-Za-z0-9-]+[ \t]*$|^\^[A-Za-z0-9-]+[ \t]*$"#
    case inlineDisplayMath = #"(?<![\\$])\$\$(?:[^$\n\\]|\\.)+?\$\$"#
    case wikilink = #"(!?)\[\[[^\]\n]+\]\]"#
    case footnoteDefinition = #"^ {0,3}\[\^[^\]\s]+\]:"#
    /// The text's brackets pair up (`[text [inner] more](address)`), as in the renderer, and it may hold `![[a.png]]`.
    case markdownLink = #"(!?)\[((?:[^\[\]\\\n]|\\.|\[[^\[\]\n]*\]|(?<=!)\[\[[^\[\]\n]+\]\])*)\]\((?:[^()\n]|\([^()\n]*\))*\)"#
    /// A single `~` inside is text, as in the reading view, and so is a `~~` between spaces.
    case strikethrough = #"(?<!(?<!\\)(?:\\\\){0,8}\\)~~(?![\s~])(?:[^~\n]|~(?!~)|(?<=[ \t])~~(?=[ \t]))+?(?<!\s)(?<!(?<!\\)(?:\\\\){0,8}\\)~~"#
    /// A single `=` inside is text, as in the reading view (`==F = ma==`), and so is a `==` between spaces.
    case highlight = #"(?<!(?<!\\)(?:\\\\){0,8}\\)==(?![\s=])(?:[^=\n]|=(?!=)|(?<=[ \t])==(?=[ \t]))+?(?<!\s)(?<!(?<!\\)(?:\\\\){0,8}\\)=="#
    /// A backslash before ASCII punctuation: the backslash hides, as Markdown reads it.
    case backslashEscape = #"\\[!-/:-@\[-`{-~]"#
    /// An HTML opening or closing tag with its attributes, whose quoted values may hold `<`, `>` and `#`.
    case htmlTag = #"</?[A-Za-z][A-Za-z0-9-]*(?:\s(?:[^<>"']|"[^"]*"|'[^']*')*)?/?>"#

    /// Every pattern reads one line at a time, so `^` and `$` match at each line's ends.
    var options: NSRegularExpression.Options { [.anchorsMatchLines] }
}
