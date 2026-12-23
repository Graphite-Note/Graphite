/**
 * File: MarkdownEditingOverLines.swift
 * ------------------------------------
 * Layer: Core
 * Description: Bold, italic, strikethrough, highlight, code and colours over a selection of several lines: each line's text gets
 *              its own markers, after its list, quote or heading marker, since inline markup ends with its paragraph.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// The markers that cannot reach over a line break. A `%%` comment can, and a formula over several lines is no markup.
    private static let markersOfOneLine: Set<String> = ["**", "__", "*", "_", "~~", "==", "`"]

    /// The part of a selection inside one line that `marker` goes around: without the spaces at its ends, since
    /// `**word **` is no bold and `$x $` no formula. Spaces alone, and a selection for a comment, stay as they are.
    static func selectionTakingMarkup(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        guard selection.length > 0, NSMaxRange(selection) <= text.length, marker == "$" || markersOfOneLine.contains(marker) else { return selection }
        let withoutSpaces = trimmingSpaces(from: selection, in: text)
        return withoutSpaces.length > 0 ? withoutSpaces : selection
    }

    /// `range` without the spaces and tabs at its ends.
    private static func trimmingSpaces(from range: NSRange, in text: NSString) -> NSRange {
        var start = range.location, end = NSMaxRange(range)
        while start < end, isSpace(text.character(at: start)) { start += 1 }
        while end > start, isSpace(text.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    /// `marker` around the text of each selected line, or taken off when every line's text has it. Blank lines, tables,
    /// rules, code blocks and the note's properties are left as written. Nil for a selection inside one line and for a
    /// marker that may reach over lines, which `togglingWrap` puts around the whole selection.
    static func togglingWrapLineByLine(_ marker: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard markersOfOneLine.contains(marker) else { return nil }
        let wrap = LineWrap(marker: marker)
        guard let phrases = phrases(ofLinesIn: selection, in: text)?.map({ phrase in wrap.includingMarkers(around: phrase, in: text) }) else { return nil }
        let removes = phrases.allSatisfy { phrase in wrap.isAround(text.substring(with: phrase)) }
        return edit(rewriting: phrases, in: text, selection: selection) { phrase in
            let written = text.substring(with: phrase)
            return removes ? wrap.removed(from: written) : wrap.added(to: written)
        }
    }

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
        var lineStart = linesRange.location
        for line in lineContents(in: text, range: linesRange) {
            defer { lineStart += (line.content + line.ending).utf16.count }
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
    private static func markerLength(of line: String) -> Int {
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

    func isAround(_ phrase: String) -> Bool {
        let units = Array(phrase.utf16)
        let opening = units.prefix { unit in unit == markerUnit }.count, closing = units.reversed().prefix { unit in unit == markerUnit }.count
        guard units.count > opening + closing else { return false }
        let isEmphasis = marker.hasPrefix("*") || marker.hasPrefix("_")
        guard (opening == markerLength && closing == markerLength) || (isEmphasis && opening == 3 && closing == 3) else { return false }
        // `**a** and **b**` holds two phrases, not one.
        return !inner(of: units).contains(marker)
    }

    func removed(from phrase: String) -> String { inner(of: Array(phrase.utf16)) }

    /// A phrase that has the markup keeps it; markup inside the phrase joins the one made.
    func added(to phrase: String) -> String {
        guard !isAround(phrase) else { return phrase }
        let content = markerLength >= 2 ? phrase.replacingOccurrences(of: marker, with: "") : phrase
        return marker + content + marker
    }

    /// `phrase` with the markers right outside it, where the selection starts or ends between them and the text.
    func includingMarkers(around phrase: NSRange, in text: NSString) -> NSRange {
        var start = phrase.location, end = NSMaxRange(phrase)
        if text.character(at: start) != markerUnit { while start > 0, text.character(at: start - 1) == markerUnit { start -= 1 } }
        if text.character(at: end - 1) != markerUnit { while end < text.length, text.character(at: end) == markerUnit { end += 1 } }
        return NSRange(location: start, length: end - start)
    }

    private func inner(of units: [unichar]) -> String {
        String(decoding: units[markerLength..<(units.count - markerLength)], as: UTF16.self)
    }
}
