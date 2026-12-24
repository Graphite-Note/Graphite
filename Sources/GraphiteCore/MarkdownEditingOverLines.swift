/**
 * File: MarkdownEditingOverLines.swift
 * ------------------------------------
 * Layer: Core
 * Description: Bold, italic, strikethrough, highlight, code and colours over a selection of several lines: each line's text gets
 *              its own markers, after its list, quote or heading marker, since inline markup ends with its paragraph.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// The markers that cannot reach over a line break. A `%%` comment can, and a formula over several lines is no markup.
    private static let markersOfOneLine: Set<String> = ["**", "__", "*", "_", "~~", "==", "`"]

    /// The part of a selection inside one line that `marker` goes around: without the spaces at its ends, since
    /// `**word **` is no bold and `$x $` no formula, and past the marker its line begins with, since `**# Title**` is no
    /// heading. Spaces or a marker alone, and a selection for a comment, stay as they are; so does a line made code.
    static func selectionTakingMarkup(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        guard selection.length > 0, NSMaxRange(selection) <= text.length, marker == "$" || markersOfOneLine.contains(marker) else { return selection }
        var withoutSpaces = trimmingSpaces(from: selection, in: text)
        let lineRange = text.lineRange(for: NSRange(location: withoutSpaces.location, length: 0))
        let contentStart = lineRange.location + markerLength(of: text.substring(with: lineRange))
        if marker != "`", withoutSpaces.location < contentStart, contentStart < NSMaxRange(withoutSpaces) {
            withoutSpaces = trimmingSpaces(from: NSRange(location: contentStart, length: NSMaxRange(withoutSpaces) - contentStart), in: text)
        }
        return withoutSpaces.length > 0 ? withoutSpaces : selection
    }

    /// `selection` without the marks of coloured texts, `~={…}` and `=~`, that markers against them would break: each that
    /// an end cuts, a closing mark it begins with or an opening one it ends with, whose text is outside, and for `~~` every
    /// mark at its ends, since beside them it reads as `~~~`, which strikes nothing and opens a code block at the start of
    /// a line. Of marks alone, such as the name in `~={red}`, a cursor at the coloured text is left. A cursor in such a
    /// mark or, for `~~`, at its outer side goes to the coloured text too.
    static func selectionInsideColorMarkers(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        let marks = colorMarkers(onLineOf: selection, in: text).map { mark in marker == "~~" ? withTildesOutside(mark, in: text) : mark }
        func isOpening(_ mark: NSRange) -> Bool { text.character(at: mark.location) == unichar(UInt8(ascii: "~")) }
        func cursorAtColoredText(of mark: NSRange) -> NSRange { NSRange(location: isOpening(mark) ? NSMaxRange(mark) : mark.location, length: 0) }
        if selection.length == 0 {
            let cursor = selection.location
            return marks.first { mark in
                cursor > mark.location && cursor < NSMaxRange(mark)
                    || marker == "~~" && cursor == (isOpening(mark) ? mark.location : NSMaxRange(mark))
            }.map(cursorAtColoredText) ?? selection
        }
        var start = selection.location, end = NSMaxRange(selection)
        while start < end, let mark = marks.first(where: { mark in
            NSLocationInRange(start, mark) && (start > mark.location || marker == "~~" || !isOpening(mark))
        }) {
            start = min(NSMaxRange(mark), end)
            while start < end, isSpace(text.character(at: start)) { start += 1 }
        }
        while start < end, let mark = marks.first(where: { mark in
            NSLocationInRange(end - 1, mark) && (end < NSMaxRange(mark) || marker == "~~" || isOpening(mark))
        }) {
            end = max(mark.location, start)
            while start < end, isSpace(text.character(at: end - 1)) { end -= 1 }
        }
        if start == end, let mark = marks.first(where: { mark in NSIntersectionRange(mark, selection).length > 0 }) { return cursorAtColoredText(of: mark) }
        return NSRange(location: start, length: end - start)
    }

    /// `mark`, one of a coloured text's, with a strikethrough's `~~` against its outer side, as in `~~~={red}text=~~~`.
    static func withTildesOutside(_ mark: NSRange, in text: NSString) -> NSRange {
        let isOpening = text.character(at: mark.location) == unichar(UInt8(ascii: "~"))
        let tildes = NSRange(location: isOpening ? mark.location - 2 : NSMaxRange(mark), length: 2)
        guard tildes.location >= 0, NSMaxRange(tildes) <= text.length, text.substring(with: tildes) == "~~" else { return mark }
        return NSUnionRange(mark, tildes)
    }

    /// The marks of the coloured texts on the line of `range`, `~={…}` and `=~`, whatever colours they name.
    static func colorMarkers(onLineOf range: NSRange, in text: NSString) -> [NSRange] {
        var lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
        guard text.range(of: "~={", options: .literal, range: lineRange).location != NSNotFound else { return [] }
        // Alone, the line of a nested item would read as code.
        while lineRange.length > 0, isSpace(text.character(at: lineRange.location)) {
            lineRange = NSRange(location: lineRange.location + 1, length: lineRange.length - 1)
        }
        return TextColorMarkup.sectionsOfAnyColorName(in: text.substring(with: lineRange) as NSString).flatMap { section in
            [section.openingMarkerRange, section.closingMarkerRange].compactMap { mark in mark.map { mark in moved(mark, by: lineRange.location) } }
        }
    }

    // MARK: Comments

    /// Comment on a selection of several lines, with each code block and formula it cuts taken in whole: a `%%` in one is code,
    /// and the other marker alone would hide the note from there on. It starts after the note's properties, which hold no
    /// comment. Beside code the markers get lines of their own: "%%```" opens no code, and its last line would then make code
    /// of the text below. Nil when `togglingWrap` can put the markers right around the selection, as inside one block.
    static func commentAroundBlocks(of selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard NSMaxRange(selection) <= text.length, text.substring(with: selection).contains(where: \.isNewline) else { return nil }
        var start = selection.location, end = NSMaxRange(selection)
        if let propertiesEnd = frontmatterEnd(in: text), start < propertiesEnd {
            guard end > propertiesEnd else { return nil }
            start = propertiesEnd
        }
        let blocks = codeBlocksAndFormulas(in: text)
        for block in blocks {
            if block.start < start, end < block.end { return nil }
            if start == block.end, end > block.nextLineStart { start = block.nextLineStart }
            if end == block.start, start < block.lineBeforeEnd { end = block.lineBeforeEnd }
            if start > block.start, start < block.end { start = block.start }
            if end > block.start, end < block.end { end = block.end }
            // The line breaks beside it are the markers' own.
            if start >= block.lineBeforeEnd, start < block.start, end > block.start { start = block.start }
            if end > block.end, end <= block.nextLineStart, start < block.end { end = block.end }
        }
        guard start < end else { return nil }
        let content = NSRange(location: start, length: end - start)
        let code = blocks.filter(\.readsAsCode)
        let startsWithCode = code.contains { block in block.start == start }, endsWithCode = code.contains { block in block.end == end }
        guard content != selection || startsWithCode || endsWithCode else { return nil }
        // Comments in it join the one made; a `%%` that is none, as in code, would end it.
        let commented = textOf(content, in: text, without: markersOfPhrases("%%", in: content, of: text))
        guard !commented.contains("%%") else {
            return MarkdownTextEdit(range: NSRange(location: selection.location, length: 0), replacement: "", selectionAfter: selection)
        }
        let lineBreak = commented.contains("\r\n") ? "\r\n" : "\n"
        let opening = "%%" + (startsWithCode ? lineBreak : ""), closing = (endsWithCode ? lineBreak : "") + "%%"
        return MarkdownTextEdit(range: content, replacement: opening + commented + closing,
                                selectionAfter: NSRange(location: start + opening.utf16.count, length: commented.utf16.count))
    }

    /// The text of `comment` without its markers, and without the line breaks that keep them off the first and last line of
    /// code, as `commentAroundBlocks` writes them.
    static func contentOfComment(_ comment: NSRange, in text: NSString) -> NSRange {
        let markerLength = 2
        var start = comment.location + markerLength
        var end = max(NSMaxRange(comment) - markerLength, start)
        func isFence(_ line: String) -> Bool {
            MarkdownFenceSyntax.opening(MarkdownQuoteSyntax.markersAndTrimmedContent(of: line, maximumDepth: .max).content) != nil
        }
        func endsLine(_ location: Int) -> Bool { text.character(at: location) == 0x0A || text.character(at: location) == 0x0D }
        // Read by itself: in the note the last line goes on with the closing marker.
        let content = text.substring(with: NSRange(location: start, length: end - start)) as NSString
        let lines = lineContents(in: content, range: NSRange(location: 0, length: content.length))
        guard lines.count > 2 else { return NSRange(location: start, length: end - start) }
        let isAfterLineBreak = comment.location == 0 || endsLine(comment.location - 1)
        let isBeforeLineBreak = NSMaxRange(comment) == text.length || endsLine(NSMaxRange(comment))
        // Code starts with a list marker too, and code that nothing closes ends with a line that is no fence.
        let code = codeBlocksAndFormulas(in: content).filter(\.readsAsCode)
        if isAfterLineBreak, lines[0].content.isEmpty, isFence(lines[1].content) || code.first?.start == lines[0].ending.utf16.count {
            start += lines[0].ending.utf16.count
        }
        if isBeforeLineBreak, let last = lines.last, !last.ending.isEmpty,
           isFence(last.content) || code.last?.end == content.length - last.ending.utf16.count { end -= last.ending.utf16.count }
        return NSRange(location: start, length: end - start)
    }

    /// Whole lines of code or of a formula: from the start of the first to the end of the last one's text.
    private struct LineBlock {
        let start: Int
        let end: Int
        /// Code, or a formula one of whose lines looks like a fence, which opens code once a marker stands before its `$$`.
        let readsAsCode: Bool
        /// Where the text of the line above ends, and where the line below starts; the block's own ends where there is none.
        let lineBeforeEnd: Int
        let nextLineStart: Int
    }

    /// The fenced code and the display formulas of a note, in order.
    private static func codeBlocksAndFormulas(in text: NSString) -> [LineBlock] {
        let lines = lineContents(in: text, range: NSRange(location: 0, length: text.length))
        let formulas = DisplayMathLines(lines.map(\.content))
        var fenceTracker = CodeFenceTracker()
        var blockLines: [(lines: ClosedRange<Int>, readsAsCode: Bool)] = []
        var lineIndex = 0
        while lineIndex < lines.count {
            let firstIndex = lineIndex
            if fenceTracker.isCodeLine(quotedLine: lines[lineIndex].content) {
                while fenceTracker.isInsideFence, lineIndex + 1 < lines.count, fenceTracker.isCodeLine(quotedLine: lines[lineIndex + 1].content) {
                    lineIndex += 1
                }
                blockLines.append((firstIndex...lineIndex, true))
            } else if let formula = formulas.opening(at: lineIndex) {
                let formulaLines = lineIndex...formula.lastLineIndex
                blockLines.append((formulaLines, lines[formulaLines].contains { line in
                    MarkdownFenceSyntax.opening(MarkdownQuoteSyntax.markersAndTrimmedContent(of: line.content, maximumDepth: .max).content) != nil
                }))
                lineIndex = formula.lastLineIndex
            }
            lineIndex += 1
        }
        var lineStarts = [0]
        for line in lines { lineStarts.append(lineStarts[lineStarts.count - 1] + (line.content + line.ending).utf16.count) }
        func contentEnd(ofLineAt index: Int) -> Int { lineStarts[index] + lines[index].content.utf16.count }
        return blockLines.map { block, readsAsCode in
            let start = lineStarts[block.lowerBound], end = contentEnd(ofLineAt: block.upperBound)
            return LineBlock(start: start, end: end, readsAsCode: readsAsCode,
                             lineBeforeEnd: block.lowerBound > 0 ? contentEnd(ofLineAt: block.lowerBound - 1) : start,
                             nextLineStart: block.upperBound + 1 < lines.count ? lineStarts[block.upperBound + 1] : end)
        }
    }

    /// Comment on a selection the note's comments touch: the markers of the comment it is, or is the text of, go, over several
    /// lines and with spaces at its ends too. Between two comments the selection becomes a third, as their markers beside it
    /// are not its own. Nil elsewhere.
    static func togglingComment(of selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return nil }
        let marker = "%%", markerLength = marker.utf16.count
        let comments = ObsidianComments.commentRanges(inNoteText: text as String)
        let withMarkers = NSRange(location: selection.location - markerLength, length: selection.length + 2 * markerLength)
        if let comment = comments.first(where: { comment in
            comment == selection || comment == withMarkers || comment.location < selection.location && contentOfComment(comment, in: text) == selection
        }) {
            let content = contentOfComment(comment, in: text)
            return MarkdownTextEdit(range: comment, replacement: text.substring(with: content),
                                    selectionAfter: NSRange(location: comment.location, length: content.length))
        }
        guard comments.contains(where: { comment in NSMaxRange(comment) == selection.location }) else { return nil }
        return MarkdownTextEdit(range: selection, replacement: marker + text.substring(with: selection) + marker,
                                selectionAfter: NSRange(location: selection.location + markerLength, length: selection.length))
    }

    /// `range` without the spaces and tabs at its ends.
    private static func trimmingSpaces(from range: NSRange, in text: NSString) -> NSRange {
        var start = range.location, end = NSMaxRange(range)
        while start < end, isSpace(text.character(at: start)) { start += 1 }
        while end > start, isSpace(text.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    /// `marker` around the text of each selected line, or taken off when every line's text has it. Blank lines, tables,
    /// rules, code blocks, formulas over several lines and the note's properties are left as written. Nil for a selection
    /// inside one line and for a marker that may reach over lines, which `togglingWrap` puts around the whole selection.
    static func togglingWrapLineByLine(_ marker: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard markersOfOneLine.contains(marker) else { return nil }
        let wrap = LineWrap(marker: marker)
        guard let phrases = phrases(ofLinesIn: selection, in: text)?.compactMap({ phrase -> NSRange? in
            let (line, phraseInLine) = lineAlone(of: phrase, in: text)
            let withoutCuts = selectionTakingCutElements(marker, in: line, selection: phraseInLine)
            guard withoutCuts.length > 0 else { return nil }
            let wholePhrase = includingCutPhrases(marker, around: withoutCuts, in: line)
            return moved(wrap.includingMarkers(around: wholePhrase, in: line), by: phrase.location - phraseInLine.location)
        }) else { return nil }
        let removes = phrases.allSatisfy { phrase in
            let (line, phraseInLine) = lineAlone(of: phrase, in: text)
            return wrap.isAround(phraseInLine, in: line)
        }
        return edit(rewriting: phrases, in: text, selection: selection) { phrase in
            let (line, phraseInLine) = lineAlone(of: phrase, in: text)
            return removes ? wrap.removed(from: phraseInLine, in: line) : wrap.added(to: phraseInLine, in: line)
        }
    }

    /// The line that holds `phrase` by itself, and the phrase's place in it. Each of many lines is read so: finding markup in
    /// the note reads it from its first line, which for every line of a long note took minutes.
    static func lineAlone(of phrase: NSRange, in text: NSString) -> (line: NSString, phraseInLine: NSRange) {
        let lineRange = text.lineRange(for: NSRange(location: phrase.location, length: 0))
        return (text.substring(with: lineRange) as NSString, moved(phrase, by: -lineRange.location))
    }

    static func moved(_ range: NSRange, by offset: Int) -> NSRange { NSRange(location: range.location + offset, length: range.length) }

    /// The text of each selected line that can take inline markup; nil for a selection inside one line.
    static func phrases(ofLinesIn selection: NSRange, in text: NSString) -> [NSRange]? {
        guard NSMaxRange(selection) <= text.length, text.substring(with: selection).contains(where: \.isNewline) else { return nil }
        return wrappablePhrases(in: text, linesRange: text.lineRange(for: selection), selection: selection)
    }

    /// One edit that gives each of `phrases`, in the note's order, the text `rewrite` makes of it, and selects them all.
    static func edit(rewriting phrases: [NSRange], in text: NSString, selection: NSRange, with rewrite: (NSRange) -> String) -> MarkdownTextEdit {
        guard let first = phrases.first, let last = phrases.last else {
            // Nothing in the selection can take the markup.
            return MarkdownTextEdit(range: NSRange(location: selection.location, length: 0), replacement: "", selectionAfter: selection)
        }
        let editedRange = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        let edited = NSMutableString(string: text.substring(with: editedRange))
        for phrase in phrases.reversed() {
            edited.replaceCharacters(in: NSRange(location: phrase.location - editedRange.location, length: phrase.length), with: rewrite(phrase))
        }
        return MarkdownTextEdit(range: editedRange, replacement: edited as String,
                                selectionAfter: NSRange(location: editedRange.location, length: edited.length))
    }

    /// The selected text of each line that can take inline markup: past the line's list, quote, checkbox or heading
    /// marker, without the spaces at its ends.
    private static func wrappablePhrases(in text: NSString, linesRange: NSRange, selection: NSRange) -> [NSRange] {
        var phrases: [NSRange] = []
        var openFence: String?
        // From inside code or properties, a closing line reads as an opening one: there each line is asked about.
        let asksAboutEachLine = isInCodeOrFrontmatter(lineStart: linesRange.location, in: text)
        // A formula's lines, its `$$` lines among them.
        let formulas = MarkdownStyleScanner.spans(in: text, range: linesRange).filter { span in span.style == .math && span.inlineElementRange == nil }
        var lineStart = linesRange.location
        for line in lineContents(in: text, range: linesRange) {
            defer { lineStart += (line.content + line.ending).utf16.count }
            let contentRange = NSRange(location: lineStart, length: line.content.utf16.count)
            if formulas.contains(where: { formula in NSIntersectionRange(formula.range, contentRange).length > 0 }) { continue }
            if asksAboutEachLine, isInCodeOrFrontmatter(lineStart: lineStart, in: text) { continue }
            let unquoted = MarkdownQuoteSyntax.markersAndTrimmedContent(of: line.content, maximumDepth: .max).content
            if let fence = openFence {
                if MarkdownFenceSyntax.closes(fence, unquoted) { openFence = nil }
                continue
            }
            if let (fence, _) = MarkdownFenceSyntax.opening(unquoted) {
                openFence = fence
                continue
            }
            guard !unquoted.hasPrefix("|"), !isRule(unquoted) else { continue }
            let contentStart = lineStart + markerLength(of: line.content)
            let contentEnd = lineStart + line.content.utf16.count
            let phraseStart = max(contentStart, selection.location), phraseEnd = min(contentEnd, NSMaxRange(selection))
            guard phraseEnd > phraseStart else { continue }
            let phrase = trimmingSpaces(from: NSRange(location: phraseStart, length: phraseEnd - phraseStart), in: text)
            if phrase.length > 0 { phrases.append(phrase) }
        }
        return phrases
    }

    /// How long the list, quote, checkbox or heading marker at the start of `line` is, spaces included.
    static func markerLength(of line: String) -> Int {
        let parsed = MarkdownListSyntax.listLine(line)
        var markers = parsed?.quotePrefix ?? ""
        if let parsed, parsed.isListItem {
            markers += parsed.indentation + parsed.marker + parsed.spacing
            if let status = parsed.taskStatus { markers += "[\(status)]" }
        }
        let rest = (line as NSString).substring(from: min(markers.utf16.count, line.utf16.count))
        let headingMarks = rest.prefix { character in character == "#" }
        let isHeading = (1...6).contains(headingMarks.count) && rest.dropFirst(headingMarks.count).first?.isWhitespace == true
        return markers.utf16.count + (isHeading ? headingMarks.utf16.count : 0)
    }

    /// `---`, `***` or `___`, a rule or a heading's underline.
    private static func isRule(_ trimmedLine: String) -> Bool {
        guard let first = trimmedLine.first, "-*_=".contains(first) else { return false }
        return trimmedLine.allSatisfy { character in character == first || character == " " }
            && trimmedLine.filter { character in character == first }.count >= 3
    }

    private static func isSpace(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x09 }
}

/// One inline marker around a phrase, by the runs of its character at the phrase's ends, as `togglingWrap` reads them:
/// `*` is not around `**bold**`, but it is around `***both***`.
private struct LineWrap {
    let marker: String
    private let markerLength: Int
    private let markerUnit: unichar

    init(marker: String) {
        self.marker = marker
        markerLength = marker.utf16.count
        markerUnit = marker.utf16.first ?? 0
    }

    func isAround(_ phrase: NSRange, in text: NSString) -> Bool {
        let units = Array(text.substring(with: phrase).utf16)
        let opening = units.prefix { unit in unit == markerUnit }.count, closing = units.reversed().prefix { unit in unit == markerUnit }.count
        if marker == "==" { return HighlightColorEditing.highlight(at: phrase, in: text) != nil }
        // One that begins or ends with a phrase of the other markup has a longer run there: `**a *b***`.
        if opening >= markerLength, closing >= markerLength, opening != closing, MarkdownEditing.isWholePhrase(marker, at: phrase, in: text) { return true }
        let isEmphasis = marker.hasPrefix("*") || marker.hasPrefix("_")
        guard units.count > opening + closing, (opening == markerLength && closing == markerLength) || (isEmphasis && opening == 3 && closing == 3),
              !MarkdownEditing.isEscaped(phrase.location, in: text) else { return false }
        let content = inner(of: phrase, in: text)
        // `**a** and **b**` holds two phrases, not one.
        return MarkdownEditing.canBePhraseContent(content, in: text)
            && (!MarkdownEditing.holdsMarker(marker, in: text.substring(with: content)) || MarkdownEditing.isWholePhrase(marker, at: phrase, in: text))
    }

    func removed(from phrase: NSRange, in text: NSString) -> String {
        MarkdownEditing.contentWithoutPhrase(phrase, content: inner(of: phrase, in: text), marker: marker, in: text).content
    }

    /// A phrase that has the markup keeps it; markup inside the phrase joins the one made.
    func added(to phrase: NSRange, in text: NSString) -> String {
        guard !isAround(phrase, in: text) else { return text.substring(with: phrase) }
        let joinedMarkers = markerLength >= 2 ? MarkdownEditing.markersOfPhrases(marker, in: phrase, of: text) : []
        return marker + MarkdownEditing.phraseContent(of: phrase, without: joinedMarkers, opening: marker, marker: marker, in: text) + marker
    }

    /// `phrase` with the markers right outside it, where the selection starts or ends between them and the text.
    func includingMarkers(around phrase: NSRange, in text: NSString) -> NSRange {
        var start = phrase.location, end = NSMaxRange(phrase)
        if text.character(at: start) != markerUnit { while start > 0, text.character(at: start - 1) == markerUnit { start -= 1 } }
        if text.character(at: end - 1) != markerUnit { while end < text.length, text.character(at: end) == markerUnit { end += 1 } }
        return NSRange(location: start, length: end - start)
    }

    private func inner(of phrase: NSRange, in text: NSString) -> NSRange {
        // A coloured highlight's emoji goes with its markers.
        if marker == "==", let highlight = HighlightColorEditing.highlight(at: phrase, in: text) { return highlight.contentRange }
        return NSRange(location: phrase.location + markerLength, length: phrase.length - 2 * markerLength)
    }
}
