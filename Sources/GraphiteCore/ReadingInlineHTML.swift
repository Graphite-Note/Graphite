/**
 * File: ReadingInlineHTML.swift
 * -----------------------------
 * Layer: Core
 * Description: The HTML Obsidian draws in a note: comments hidden, line breaks, highlights, underline, raised and lowered text,
 *              spans that colour their text or its background, tags that make text smaller or larger, and tables.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import Foundation

/// The HTML Obsidian draws in a note: comments are hidden, `<br>` breaks the line (the form
/// Graphite's own table editor writes in a cell), `<mark>` highlights, `<u>` underlines, `<sub>`
/// and `<sup>` lower and raise their text, `<kbd>` and `<code>` are code, `<ins>` underlines,
/// `<b>`, `<i>`, `<s>` and `<strike>` are the styles their Markdown marks give, with or without
/// attributes (`<b class="key">`), and `<a href="https://…">` is a link: those were printed as
/// written (reported 2026-12-13, #412). A `<span>` colours its text or its background, and a `<mark>`
/// with a background of its own takes that instead of the highlight's (`markingColorSpans`). `<span>`, `<font>`, `<small>` and `<big>` draw their text
/// in the size and color they give it (`ReadingInlineHTMLStyle`), and so do `<div>`, `<p>` and
/// `<center>` opened and closed on one line; their tags are never shown. Such a tag alone on a
/// line before a blank line, a wrapper around the blocks that follow, is hidden, as Obsidian's
/// reading view draws it, a section of its own. A `<div>` that opens an HTML block over
/// several lines stays as written, as Markdown is not read inside it (`InlineHTMLStyleTags`).
/// A `<table>` on lines of its own was made a Markdown table before (`HTMLTableSyntax`). Code, fenced
/// or in a span, is left as written, and so is a tag after a backslash (`\<b>`). The reading view and Live Preview's rendered blocks both
/// read the result through `ReadingMarkers`.
enum ReadingInlineHTML {
    private static let tagPattern = ReadingInlineHTMLPattern.tagPattern.compiled()
    private static let linkTagPattern = ReadingInlineHTMLPattern.linkTagPattern.compiled()

    static func prepared(_ writtenMarkdown: String) -> String {
        guard writtenMarkdown.contains("<") else { return writtenMarkdown }
        let markdown = markingColorSpans(in: removingComments(from: writtenMarkdown))
        let source = markdown as NSString
        let wholeText = NSRange(location: 0, length: source.length)
        let matches = tagPattern.matches(in: markdown, range: wholeText)
        let linkMatches = linkTagPattern.matches(in: markdown, range: wholeText)
        var replacements = styledTagReplacements(InlineHTMLStyleTags.found(in: source))
        if !matches.isEmpty || !linkMatches.isEmpty {
            let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
            replacements += tagReplacements(for: matches.filter { match in
                !codeRanges.intersects(match.range) && !MarkdownLinkSyntax.isEscaped(match.range.location, in: source)
            }, in: source)
            for match in linkMatches where !codeRanges.intersects(match.range) && !MarkdownLinkSyntax.isEscaped(match.range.location, in: source) {
                replacements.append((match.range, markdownLink(for: match, in: source)))
            }
        }
        guard !replacements.isEmpty else { return markdown }
        let output = NSMutableString(string: markdown)
        for replacement in replacements.sorted(by: { first, second in first.range.location > second.range.location }) {
            output.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return output as String
    }

    /// `markdown` without its comments on one line, taken out before its tags are read: a tag in a comment goes with it.
    /// Those over several lines are gone before (`HTMLCommentsOverLines`).
    private static func removingComments(from markdown: String) -> String {
        let source = markdown as NSString
        guard HTMLCommentsOnALine.mayHoldAny(in: source) else { return markdown }
        return ObsidianComments.removing(HTMLCommentsOnALine.ranges(in: source, codeRanges: MarkdownCodeRanges.rangeSet(in: source)), from: markdown)
    }

    /// Each pair of styled tags made the markers of the look it gives (a pair of no look is
    /// hidden), and a wrapper or a tag with no partner hidden; a block tag that opens an HTML
    /// block is not among them and stays as written.
    private static func styledTagReplacements(_ styleTags: InlineHTMLStyleTags) -> [(range: NSRange, text: String)] {
        var replacements = (styleTags.wrapperTagRanges + styleTags.unpairedTagRanges).map { tagRange in (range: tagRange, text: "") }
        for element in styleTags.elements {
            replacements.append((element.openingTagRange, openingMarkers(of: element.style)))
            replacements.append((element.closingTagRange, closingMarkers(of: element.style)))
        }
        return replacements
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

    /// The tags made Markdown delimiters, which are only shown as what they stand for in pairs.
    private static let delimiterTagNames: Set<String> = ["b", "strong", "i", "em", "s", "del", "strike", "kbd", "code"]

    /// What each match of `tagPattern` is replaced by. As in Obsidian a closing tag whose opening tag is not before it in its
    /// paragraph, or is text there (`\<b>x</b>`), is not shown, nor are the delimiters of a tag never closed there or empty.
    private static func tagReplacements(for matches: [NSTextCheckingResult], in source: NSString) -> [(range: NSRange, text: String)] {
        var replacements: [(range: NSRange, text: String)] = []
        var openTags: [(name: String, replacementIndex: Int)] = []
        func hideDelimiters(of openTag: (name: String, replacementIndex: Int)) {
            if delimiterTagNames.contains(openTag.name) { replacements[openTag.replacementIndex].text = "" }
        }
        var previousEnd = 0
        for match in matches {
            if !openTags.isEmpty, InlineHTMLStyleTags.containsBlankLine(in: source, from: previousEnd, to: match.range.location) {
                openTags.forEach(hideDelimiters)
                openTags.removeAll()
            }
            var text = replacement(for: match, in: source)
            if match.range(at: 4).location != NSNotFound {
                let name = source.substring(with: match.range(at: 4)).lowercased()
                if match.range(at: 4).location == match.range.location + 1 {
                    openTags.append((name, replacements.count))
                } else if let openIndex = openTags.lastIndex(where: { openTag in openTag.name == name }) {
                    let openTag = openTags.remove(at: openIndex)
                    let textBefore = NSRange(location: previousEnd, length: match.range.location - previousEnd)
                    if delimiterTagNames.contains(name), openTag.replacementIndex == replacements.count - 1,
                       source.substring(with: textBefore).allSatisfy(\.isWhitespace) {
                        hideDelimiters(of: openTag)
                        text = ""
                    }
                } else {
                    text = ""
                }
            }
            previousEnd = NSMaxRange(match.range)
            replacements.append((match.range, text))
        }
        openTags.forEach(hideDelimiters)
        return replacements
    }

    /// The replacement of a tag on its own.
    private static func replacement(for match: NSTextCheckingResult, in source: NSString) -> String {
        let tag = source.substring(with: match.range).lowercased()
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
        case "u", "ins": return String(isClosing ? ReadingMarkers.underlineEndMarker : ReadingMarkers.underlineStartMarker)
        case "kbd", "code": return "`"
        case "b", "strong": return "**"
        case "i", "em": return "*"
        default: return "~~"
        }
    }

    /// `<a href="https://…">text</a>` as a Markdown link, whose text is the address when the tag holds none.
    private static func markdownLink(for match: NSTextCheckingResult, in source: NSString) -> String {
        let address = source.substring(with: match.range(at: 1))
        let text = source.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let linkText = (text.isEmpty ? address : text).replacingOccurrences(of: "]", with: "\\]")
        return "[\(linkText)](<\(address)>)"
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
    /// A `<sub>` or `<sup>` pair (groups 1 and 2), `<br>` (group 3), or one tag of the
    /// simple others, with or without attributes (group 4). The tags that size or colour text are
    /// `InlineHTMLStyleTags`'.
    case tagPattern = #"<(sub|sup)>([^<\n]*)</\1>|(<br\h*/?>)|</?(mark|u|ins|kbd|code|b|strong|i|em|s|del|strike)(?:\s[^<>\n]*)?>"#
    /// A link to an address with a scheme: its address and its text (groups 1 and 2).
    case linkTagPattern = #"<a\s[^<>\n]*?href\s*=\s*["']([a-z][a-z0-9+.-]*:[^"'\s<>]+)["'][^<>\n]*>([^<\n]*)</a>"#

    var options: NSRegularExpression.Options { [.caseInsensitive] }
}
