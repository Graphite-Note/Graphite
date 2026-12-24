/**
 * File: ReadingInlineMarking.swift
 * --------------------------------
 * Layer: Core
 * Description: Rewrites a note's tasks, colors and highlights for the reading view, and removes block identifiers.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import Foundation

/// The reading-view rewrite of a note's inline Obsidian syntax that Markdown renderers do
/// not know: tasks, color sections and highlights become `ReadingMarkers`, which the view
/// turns into checkboxes and attributes, and block identifiers are removed.
enum ReadingInlineMarking {
    private static let highlightPattern = ReadingInlineMarkingPattern.highlightPattern.compiled()

    /// Writes each task's brackets as `ReadingTasks.markedText(for:)`, which the reading view
    /// draws as a checkbox.
    /// - Parameters:
    ///   - lineIndices: For each line of `markdown`, the index `taskLocation` knows it by;
    ///     nil when the lines cannot be told apart any more.
    ///   - taskLocation: Where a line's task is in the note; see `preparedForReading`.
    static func markingTasks(in markdown: String, lineIndices: [Int]? = nil,
                             taskLocation: ((_ lineIndex: Int, _ status: Unicode.Scalar) -> ReadingTasks.Location?)? = nil) -> String {
        let taskPattern = ReadingTasks.pattern
        var fenceTracker = CodeFenceTracker()
        let lines = markdown.components(separatedBy: "\n")
        let knownLineIndices = lineIndices?.count == lines.count ? lineIndices : nil
        return lines.enumerated().map { linePosition, line in
            if fenceTracker.isCodeLine(quotedLine: line) { return line }
            let source = line as NSString
            guard let match = taskPattern.firstMatch(in: line, range: NSRange(location: 0, length: source.length)),
                  let status = source.substring(with: match.range(at: 2)).unicodeScalars.first else { return line }
            let location = knownLineIndices.flatMap { knownLineIndices in taskLocation?(knownLineIndices[linePosition], status) }
            return source.substring(with: match.range(at: 1)) + ReadingTasks.markedText(for: ReadingTasks.MarkedTask(status: status, location: location))
                + source.substring(from: NSMaxRange(match.range))
        }.joined(separator: "\n")
    }

    private static let blockIdentifierPattern = ReadingInlineMarkingPattern.blockIdentifierPattern.compiled()

    /// Block `^id`s mark blocks for links; Obsidian does not show them when reading. Code
    /// and display math are left alone, so `x ^2` at the end of a formula line stays.
    static func removingBlockIdentifiers(from markdown: String) -> String {
        guard markdown.contains("^") else { return markdown }
        let lines = markdown.components(separatedBy: "\n")
        let mathLines = DisplayMathLines(lines)
        var fenceTracker = CodeFenceTracker()
        var lastMathLineIndex: Int?
        var outputLines: [String] = []
        outputLines.reserveCapacity(lines.count)
        for (lineIndex, line) in lines.enumerated() {
            let source = line as NSString
            var searchStart = 0
            if let lastLineIndex = lastMathLineIndex {
                if lineIndex == lastLineIndex { lastMathLineIndex = nil }
                guard lineIndex == lastLineIndex, let closingOffset = DisplayMathLines.closingDelimiterOffset(in: line) else {
                    outputLines.append(line)
                    continue
                }
                // An identifier may follow the closing `$$` of a formula.
                searchStart = closingOffset + 2
            } else if fenceTracker.isCodeLine(quotedLine: line) {
                outputLines.append(line)
                continue
            } else if let opening = mathLines.opening(at: lineIndex) {
                // The end of the line, where an identifier would be, is inside the formula.
                if opening.lastLineIndex > lineIndex { lastMathLineIndex = opening.lastLineIndex }
                outputLines.append(line)
                continue
            }
            let searchRange = NSRange(location: searchStart, length: source.length - searchStart)
            outputLines.append(blockIdentifierPattern.stringByReplacingMatches(in: line, range: searchRange, withTemplate: ""))
        }
        return outputLines.joined(separator: "\n")
    }

    static func markingColors(in markdown: String, paletteHexByName: [String: String]) -> String {
        guard (markdown as NSString).range(of: "~={", options: .literal).location != NSNotFound else { return markdown }
        // Read from the copy that is changed below: a Swift string with an accent in it is slow to read by position.
        let output = NSMutableString(string: markdown)
        let sections = TextColorMarkup.sections(in: output, paletteHexByName: paletteHexByName)
        guard !sections.isEmpty else { return markdown }
        // Replacements are applied from the end so earlier ranges stay valid.
        var replacements: [(range: NSRange, text: String)] = []
        for section in sections {
            let openingMarkers = String(ReadingMarkers.colorStartMarker) + section.hexColor + String(ReadingMarkers.colorHexEndMarker)
            replacements.append((section.openingMarkerRange, openingMarkers))
            if let closingRange = section.closingMarkerRange {
                replacements.append((closingRange, String(ReadingMarkers.colorEndMarker)))
            } else {
                replacements.append((NSRange(location: NSMaxRange(section.contentRange), length: 0), String(ReadingMarkers.colorEndMarker)))
            }
        }
        for replacement in replacements.sorted(by: { firstReplacement, secondReplacement in
            firstReplacement.range.location > secondReplacement.range.location
                || (firstReplacement.range.location == secondReplacement.range.location && firstReplacement.range.length > secondReplacement.range.length)
        }) {
            output.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return output as String
    }

    /// Highlights a paragraph's `==text==`, which may go on over the paragraph's next lines, as in Obsidian, whose reading
    /// view reads a paragraph's lines as one text: a highlight across lines showed its `==` (#412).
    static func markingHighlights(in markdown: String) -> String {
        guard markdown.contains("==") else { return markdown }
        let lines = markdown.components(separatedBy: "\n")
        var fenceTracker = CodeFenceTracker()
        let isCodeLine = lines.map { line in fenceTracker.isCodeLine(quotedLine: line) }
        var outputLines: [String] = []
        outputLines.reserveCapacity(lines.count)
        var lineIndex = 0
        while lineIndex < lines.count {
            guard !isCodeLine[lineIndex] else {
                outputLines.append(lines[lineIndex])
                lineIndex += 1
                continue
            }
            var paragraphEnd = lineIndex + 1
            while paragraphEnd < lines.count, !isCodeLine[paragraphEnd], continuesParagraph(lines[paragraphEnd - 1], with: lines[paragraphEnd]) {
                paragraphEnd += 1
            }
            let paragraph = lines[lineIndex..<paragraphEnd].joined(separator: "\n")
            outputLines.append(paragraph.contains("==") ? markingHighlights(inParagraph: paragraph) : paragraph)
            lineIndex = paragraphEnd
        }
        return outputLines.joined(separator: "\n")
    }

    private static func markingHighlights(inParagraph paragraph: String) -> String {
        let source = paragraph as NSString
        let wholeParagraph = NSRange(location: 0, length: source.length)
        // `==` in a code span, of any number of backticks, is no mark of a highlight; the highlight may hold the code.
        let withoutCode = NSMutableString(string: paragraph)
        for code in MarkdownCodeRanges.codeSpans(in: source, range: wholeParagraph).map(\.range) {
            withoutCode.replaceCharacters(in: code, with: String(repeating: "`", count: code.length))
        }
        let output = NSMutableString(string: paragraph)
        for match in highlightPattern.matches(in: withoutCode as String, range: wholeParagraph).reversed() {
            output.replaceCharacters(in: match.range, with: markedHighlight(content: match.range(at: 1), in: source))
        }
        return output as String
    }

    /// A highlight's text between its markers; a colour emoji at its start (`==🔴text==`) becomes the colour's name in
    /// the coloured highlight's markers, and is not shown.
    private static func markedHighlight(content: NSRange, in source: NSString) -> String {
        if let emoji = HighlightColor.emoji(at: content.location, in: source), emoji.length < content.length {
            let text = source.substring(with: NSRange(location: content.location + emoji.length, length: content.length - emoji.length))
            return String(ReadingMarkers.coloredHighlightStartMarker) + emoji.color.rawValue + String(ReadingMarkers.colorHexEndMarker)
                + text + String(ReadingMarkers.coloredHighlightEndMarker)
        }
        return String(ReadingMarkers.highlightStartMarker) + source.substring(with: content) + String(ReadingMarkers.highlightEndMarker)
    }

    private static let quotePrefixPattern = ReadingInlineMarkingPattern.quotePrefixPattern.compiled()
    private static let paragraphEndingLinePattern = ReadingInlineMarkingPattern.paragraphEndingLinePattern.compiled()
    private static let blockOpeningLinePattern = ReadingInlineMarkingPattern.blockOpeningLinePattern.compiled()

    /// Whether `nextLine` goes on with the paragraph of `line`: both hold text at the same depth of quotes, neither is a
    /// heading, a table row, a callout's title, a formula's `$$` or a rule, and `nextLine` opens no block of its own
    /// (a list item, a fence, HTML, a footnote). A list item's text goes on over its next lines that are not items.
    static func continuesParagraph(_ line: String, with nextLine: String) -> Bool {
        let (lineDepth, lineText) = quotedText(of: line), (nextDepth, nextText) = quotedText(of: nextLine)
        guard lineDepth == nextDepth, !lineText.isEmpty, !nextText.isEmpty else { return false }
        func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
            pattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
        }
        return !matches(paragraphEndingLinePattern, lineText) && !matches(paragraphEndingLinePattern, nextText) && !matches(blockOpeningLinePattern, nextText)
    }

    /// The number of `>` a line is quoted with, and its text after them, without the spaces around it.
    private static func quotedText(of line: String) -> (depth: Int, text: String) {
        let source = line as NSString
        let prefixLength = quotePrefixPattern.firstMatch(in: line, range: NSRange(location: 0, length: source.length))?.range.length ?? 0
        let prefix = source.substring(to: prefixLength)
        return (prefix.reduce(0) { depth, character in character == ">" ? depth + 1 : depth },
                source.substring(from: prefixLength).trimmingCharacters(in: .whitespaces))
    }
}

/// The constant patterns of `ReadingInlineMarking`; `StaticPatternTests` compiles every case.
enum ReadingInlineMarkingPattern: String, StaticPatternSet {
    /// A single `=` inside is text, as in Obsidian (`==F = ma==`), and so are a `==` between spaces (`==a == b==`) and the `=` of a link's address the reading
    /// view writes before highlights are marked (`==see [[Note]]==` becomes `==see [Note](graphite://open?target=Note)==`):
    /// a highlight with a link or a footnote in it showed its `==` (reported 2026-12-13, #412). `\=` is how a formula's
    /// `=` reads here, after `ReadingMathPreparation` protected it.
    /// The text may hold a line break, of a paragraph's lines (`markingHighlights(in:)`).
    case highlightPattern = #"(?<![=~])==(?![\s=~])((?:[^=]|=(?!=)|(?<=[ \t])==(?=[ \t]))+?)(?<!\s)==(?!=)"#
    case quotePrefixPattern = #"^[ \t]*(?:>[ \t]?)*"#
    /// A line that is a paragraph of its own: a heading, a table row, a callout's title, a formula's `$$` or a rule.
    case paragraphEndingLinePattern = #"^(?:#{1,6}(?:\s|$)|\[!|\$\$|(?:[-*_=][ \t]*)+$)|\|"#
    /// A line that opens a block of its own: a list item, a fence, HTML or a footnote's text.
    case blockOpeningLinePattern = #"^(?:[-+*][ \t]|\d{1,9}[.)](?:[ \t]|$)|```|~~~|<|\[\^[^\]]+\]:)"#
    case blockIdentifierPattern = #"(?:[ \t]+|^)\^[A-Za-z0-9-]+[ \t]*$"#
}
