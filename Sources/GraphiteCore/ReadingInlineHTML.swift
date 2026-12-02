/**
 * File: ReadingInlineHTML.swift
 * -----------------------------
 * Layer: Core
 * Description: The HTML Obsidian draws in a note: comments hidden, line breaks, highlights, underline, raised and lowered text,
 *              spans that colour their text or its background, and tags that make text smaller or larger.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 02/12/2026
 */

import Foundation

/// The HTML Obsidian draws in a note: comments are hidden, `<br>` breaks the line (the form
/// Graphite's own table editor writes in a cell), `<mark>` highlights, `<u>` underlines, `<sub>`
/// and `<sup>` lower and raise their text, `<kbd>` is code and `<b>`, `<i>` and `<s>` are the
/// styles their Markdown marks give. A `<span>` colours its text or its background
/// (`markingColorSpans`). `<span>`, `<font>`, `<small>` and `<big>` draw their text
/// in the size and color they give it (`ReadingInlineHTMLStyle`), and so do `<div>`, `<p>` and
/// `<center>` opened and closed on one line; their tags are never shown. Such a tag alone on a
/// line before a blank line, a wrapper around the blocks that follow, is hidden, as Obsidian's
/// reading view draws it, a section of its own. A `<div>` that opens an HTML block over
/// several lines stays as written, as Markdown is not read inside it. Code, fenced or in a
/// span, is left as written. The reading view and Live Preview's rendered blocks both read the
/// result through `ReadingMarkers`.
enum ReadingInlineHTML {
    private static let tagPattern = ReadingInlineHTMLPattern.tagPattern.compiled()
    /// The tags that open a block of HTML: their size and color count only on one line.
    private static let blockTagNames: Set<String> = ["div", "p", "center"]

    static func prepared(_ writtenMarkdown: String) -> String {
        guard writtenMarkdown.contains("<") else { return writtenMarkdown }
        let markdown = markingColorSpans(in: writtenMarkdown)
        let source = markdown as NSString
        let matches = tagPattern.matches(in: markdown, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return markdown }
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        var replacements: [String?] = matches.map { match in
            codeRanges.intersects(match.range) ? nil : replacement(for: match, in: source)
        }
        pairStyledTags(matches, in: source, replacements: &replacements)
        let output = NSMutableString(string: markdown)
        for (match, replacement) in zip(matches, replacements).reversed() {
            if let replacement { output.replaceCharacters(in: match.range, with: replacement) }
        }
        return output as String
    }

    /// Each colour or background span's tags made the reading view's markers (`HTMLColorSpans`): its size opens first,
    /// then the text colour, then the background, and they close in the reverse order.
    static func markingColorSpans(in markdown: String) -> String {
        let source = markdown as NSString
        let spans = HTMLColorSpans.spans(in: source)
        guard !spans.isEmpty else { return markdown }
        var replacements: [(range: NSRange, text: String)] = []
        for span in spans {
            // A size in the same `style` as the colour (`<span style="color:…; font-size:…">`) is kept too.
            let fontScale = ReadingInlineHTMLStyle.style(ofTag: "span", attributes: source.substring(with: span.openingTagRange)).fontScale
            var opening = fontScale.map(fontScaleOpeningMarkers) ?? "", closing = fontScale == nil ? "" : String(ReadingMarkers.fontScaleEndMarker)
            if let textHex = span.textHex {
                opening += String(ReadingMarkers.colorStartMarker) + textHex + String(ReadingMarkers.colorHexEndMarker)
                closing = String(ReadingMarkers.colorEndMarker) + closing
            }
            if let backgroundHex = span.backgroundHex {
                opening += String(ReadingMarkers.backgroundStartMarker) + backgroundHex + String(ReadingMarkers.colorHexEndMarker)
                closing = String(ReadingMarkers.backgroundEndMarker) + closing
            }
            replacements.append((span.openingTagRange, opening))
            replacements.append((span.closingTagRange, closing))
        }
        let output = NSMutableString(string: markdown)
        for replacement in replacements.sorted(by: { first, second in first.range.location > second.range.location }) {
            output.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return output as String
    }

    /// An opening `<span>`, `<font>`, `<small>`, `<big>`, `<div>`, `<p>` or `<center>` still open.
    private struct OpenTag {
        let name: String
        let matchIndex: Int
        let style: ReadingInlineHTMLStyle
    }

    /// The replacements of the styled tags (groups 5 to 7): each opening and its closing become
    /// the markers of the look it gives, a tag of no look or with no partner is hidden. A blank
    /// line closes every tag, as each paragraph is drawn on its own. A block tag is replaced
    /// only within its line or alone on a line before a blank line; otherwise it opens an HTML
    /// block, and it and its closing stay as written.
    private static func pairStyledTags(_ matches: [NSTextCheckingResult], in source: NSString, replacements: inout [String?]) {
        var openTags: [OpenTag] = []
        var previousEnd = 0
        // A tag in code has no replacement; it is neither paired nor changed.
        for (matchIndex, match) in matches.enumerated() where replacements[matchIndex] != nil {
            let openingName = match.range(at: 5).location == NSNotFound ? nil : source.substring(with: match.range(at: 5)).lowercased()
            let closingName = match.range(at: 7).location == NSNotFound ? nil : source.substring(with: match.range(at: 7)).lowercased()
            guard openingName != nil || closingName != nil else { continue }
            if containsBlankLine(in: source, from: previousEnd, to: match.range.location) { openTags.removeAll() }
            previousEnd = NSMaxRange(match.range)
            if let openingName {
                let isBlockTag = blockTagNames.contains(openingName)
                if isBlockTag, isAloneBeforeBlankLine(match.range, in: source) { continue }
                if isBlockTag { replacements[matchIndex] = nil }
                let attributes = match.range(at: 6).location == NSNotFound ? "" : source.substring(with: match.range(at: 6))
                openTags.append(OpenTag(name: openingName, matchIndex: matchIndex, style: .style(ofTag: openingName, attributes: attributes)))
                continue
            }
            guard let closingName else { continue }
            guard let openIndex = openTags.lastIndex(where: { openTag in openTag.name == closingName }) else {
                if blockTagNames.contains(closingName), !isAloneBeforeBlankLine(match.range, in: source) { replacements[matchIndex] = nil }
                continue
            }
            let openTag = openTags[openIndex]
            openTags.removeSubrange(openIndex...)
            if blockTagNames.contains(closingName) {
                let openingEnd = NSMaxRange(matches[openTag.matchIndex].range)
                let between = NSRange(location: openingEnd, length: match.range.location - openingEnd)
                let isOnOneLine = source.range(of: "\n", options: [], range: between).location == NSNotFound
                guard isOnOneLine else { replacements[matchIndex] = nil; continue }
            }
            replacements[openTag.matchIndex] = openingMarkers(of: openTag.style)
            replacements[matchIndex] = closingMarkers(of: openTag.style)
        }
    }

    private static func openingMarkers(of style: ReadingInlineHTMLStyle) -> String {
        var markers = style.fontScale.map(fontScaleOpeningMarkers) ?? ""
        if let colorHex = style.colorHex { markers += "\(ReadingMarkers.colorStartMarker)\(colorHex)\(ReadingMarkers.colorHexEndMarker)" }
        return markers
    }

    /// The start of a run whose font is scaled by `scale`: the marker, the factor to a thousandth, the value's end.
    private static func fontScaleOpeningMarkers(_ scale: Double) -> String {
        "\(ReadingMarkers.fontScaleStartMarker)\((scale * 1000).rounded() / 1000)\(ReadingMarkers.colorHexEndMarker)"
    }

    private static func closingMarkers(of style: ReadingInlineHTMLStyle) -> String {
        (style.colorHex == nil ? "" : String(ReadingMarkers.colorEndMarker)) + (style.fontScale == nil ? "" : String(ReadingMarkers.fontScaleEndMarker))
    }

    /// Whether a line with only spaces and tabs lies between `start` and `end`.
    private static func containsBlankLine(in source: NSString, from start: Int, to end: Int) -> Bool {
        var lineHasText = true
        for offset in start..<max(start, end) {
            switch source.character(at: offset) {
            case 0x0A:
                if !lineHasText { return true }
                lineHasText = false
            case 0x20, 0x09, 0x0D: continue
            default: lineHasText = true
            }
        }
        return false
    }

    /// Whether the tag at `range` is all its line holds, and the next line is blank or there is none.
    private static func isAloneBeforeBlankLine(_ range: NSRange, in source: NSString) -> Bool {
        let lineRange = source.lineRange(for: range)
        let line = source.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        guard line == source.substring(with: range) else { return false }
        let nextLineStart = NSMaxRange(lineRange)
        guard nextLineStart < source.length else { return true }
        let nextLine = source.substring(with: source.lineRange(for: NSRange(location: nextLineStart, length: 0)))
        return nextLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The replacement of a tag on its own: "" for a styled tag (groups 5 to 7), which
    /// `pairStyledTags` gives its markers.
    private static func replacement(for match: NSTextCheckingResult, in source: NSString) -> String {
        let tag = source.substring(with: match.range).lowercased()
        if tag.hasPrefix("<!--") { return "" }
        if match.range(at: 1).location != NSNotFound {
            // `<sub>…</sub>` and `<sup>…</sup>`: the text in lowered or raised characters when it has them all.
            let isSubscript = source.substring(with: match.range(at: 1)).lowercased() == "sub"
            let text = source.substring(with: match.range(at: 2))
            return shifted(text, subscripted: isSubscript) ?? text
        }
        if match.range(at: 3).location != NSNotFound { return String(ReadingMarkers.lineBreakMarker) }
        if match.range(at: 4).location == NSNotFound { return "" }
        let isClosing = tag.hasPrefix("</")
        switch source.substring(with: match.range(at: 4)).lowercased() {
        case "mark": return String(isClosing ? ReadingMarkers.highlightEndMarker : ReadingMarkers.highlightStartMarker)
        case "u": return String(isClosing ? ReadingMarkers.underlineEndMarker : ReadingMarkers.underlineStartMarker)
        case "kbd": return "`"
        case "b", "strong": return "**"
        case "i", "em": return "*"
        default: return "~~"
        }
    }

    private static let superscripts: [Character: Character] = [
        "0": "\u{2070}", "1": "\u{00B9}", "2": "\u{00B2}", "3": "\u{00B3}", "4": "\u{2074}", "5": "\u{2075}", "6": "\u{2076}", "7": "\u{2077}",
        "8": "\u{2078}", "9": "\u{2079}", "+": "\u{207A}", "-": "\u{207B}", "=": "\u{207C}", "(": "\u{207D}", ")": "\u{207E}", "n": "\u{207F}", "i": "\u{2071}",
    ]
    private static let subscripts: [Character: Character] = [
        "0": "\u{2080}", "1": "\u{2081}", "2": "\u{2082}", "3": "\u{2083}", "4": "\u{2084}", "5": "\u{2085}", "6": "\u{2086}", "7": "\u{2087}",
        "8": "\u{2088}", "9": "\u{2089}", "+": "\u{208A}", "-": "\u{208B}", "=": "\u{208C}", "(": "\u{208D}", ")": "\u{208E}", "a": "\u{2090}", "e": "\u{2091}",
        "o": "\u{2092}", "x": "\u{2093}", "h": "\u{2095}", "k": "\u{2096}", "l": "\u{2097}", "m": "\u{2098}", "n": "\u{2099}", "p": "\u{209A}", "s": "\u{209B}", "t": "\u{209C}",
    ]

    /// `text` in subscript or superscript characters; nil when one of its characters has none.
    private static func shifted(_ text: String, subscripted: Bool) -> String? {
        guard !text.isEmpty else { return nil }
        let table = subscripted ? subscripts : superscripts
        var shiftedCharacters = ""
        for character in text {
            guard let shiftedCharacter = table[character] else { return nil }
            shiftedCharacters.append(shiftedCharacter)
        }
        return shiftedCharacters
    }
}

/// The constant patterns of `ReadingInlineHTML`; `StaticPatternTests` compiles every case.
enum ReadingInlineHTMLPattern: String, StaticPatternSet {
    /// A comment, a `<sub>` or `<sup>` pair (groups 1 and 2), `<br>` (group 3), one tag of the
    /// simple others (group 4), a styled tag opening with its attributes (groups 5 and 6), or its closing (group 7).
    case tagPattern = #"""
        <!--[\s\S]*?-->|<(sub|sup)>([^<\n]*)</\1>|(<br\h*/?>)|</?(mark|u|kbd|b|strong|i|em|s|del)>
        |<(span|font|small|big|div|p|center)(?:\h+([^<>\n]*))?>|</(span|font|small|big|div|p|center)\h*>
        """#

    /// Written over two lines: the whitespace between them is not part of the pattern.
    var options: NSRegularExpression.Options { [.caseInsensitive, .allowCommentsAndWhitespace] }
}
