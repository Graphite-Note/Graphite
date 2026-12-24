/**
 * File: HTMLColorSpans.swift
 * --------------------------
 * Layer: Core
 * Description: Inline HTML spans that colour their text or its background (`<span style="color:#e03e3e">…</span>`), as the
 *              Notion importer writes Notion's colours and Obsidian draws them: found, recoloured and removed.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

/// A span of the note whose style gives its text a colour, its background a colour, or both: a `<span>`, or a `<mark>`
/// with a background of its own, as the community plugin Highlightr writes.
public struct HTMLColorSpan: Equatable, Sendable {
    public let openingTagRange: NSRange
    public let closingTagRange: NSRange
    public let contentRange: NSRange
    /// Canonical lowercase `#rrggbb` or `#rrggbbaa`.
    public let textHex: String?
    public let backgroundHex: String?
    /// Nesting depth among the note's spans; deeper spans win where they overlap.
    public let depth: Int
}

public enum HTMLColorSpans {
    private static let tagPattern = HTMLColorSpansPattern.tag.compiled()
    private static let stylePattern = HTMLColorSpansPattern.style.compiled()
    /// Spans are looked for in at most this many characters of a block: a note's coloured words, not a whole book.
    static let maximumScannedLength = 200_000

    /// How the tags of the spans start: a text with none of them has no span.
    public static let tagStarts = ["<span", "<mark"]

    /// The colour and background spans of `text`, in the order they open. A span in code or after a backslash stays text, and a span
    /// that is never closed colours nothing, as in Obsidian. A blank line closes every span, as `InlineHTMLStyleTags` says.
    /// A `<mark>` without a background is a plain highlight and not among them.
    public static func spans(in text: NSString) -> [HTMLColorSpan] {
        guard text.length <= maximumScannedLength, ASCIIMarkerSearch.mayContainAnyCaseInsensitively(tagStarts, in: text) else { return [] }
        let codeRanges = MarkdownCodeRanges.rangeSet(in: text)
        var openTags: [(name: String, range: NSRange, textHex: String?, backgroundHex: String?)] = []
        var found: [HTMLColorSpan] = []
        var previousEnd = 0
        for match in tagPattern.matches(in: text as String, range: NSRange(location: 0, length: text.length)) where !codeRanges.intersects(match.range) {
            if InlineHTMLStyleTags.containsBlankLine(in: text, from: previousEnd, to: match.range.location) { openTags.removeAll() }
            previousEnd = NSMaxRange(match.range)
            if MarkdownLinkSyntax.isEscaped(match.range.location, in: text) { continue }
            if match.range(at: 1).location != NSNotFound {
                let name = text.substring(with: match.range(at: 1)).lowercased()
                guard let openingIndex = openTags.lastIndex(where: { openTag in openTag.name == name }) else { continue }
                let opening = openTags.remove(at: openingIndex)
                guard opening.textHex != nil || opening.backgroundHex != nil else { continue }
                let contentStart = NSMaxRange(opening.range)
                found.append(HTMLColorSpan(openingTagRange: opening.range, closingTagRange: match.range,
                                           contentRange: NSRange(location: contentStart, length: match.range.location - contentStart),
                                           textHex: opening.textHex, backgroundHex: opening.backgroundHex, depth: openingIndex))
            } else {
                let name = text.substring(with: match.range(at: 2)).lowercased()
                let attributes = match.range(at: 3).location == NSNotFound ? "" : text.substring(with: match.range(at: 3))
                let colors = self.colors(inAttributes: attributes)
                let isPlainHighlight = name == "mark" && colors.background == nil
                openTags.append((name, match.range, isPlainHighlight ? nil : colors.text, colors.background))
            }
        }
        return found.sorted { firstSpan, secondSpan in firstSpan.openingTagRange.location < secondSpan.openingTagRange.location }
    }

    /// `text` with the tags of its colour and background spans taken out and their text kept: a coloured heading as the
    /// outline lists it.
    public static func textWithoutTags(_ text: String) -> String {
        let tagRanges = spans(in: text as NSString).flatMap { span in [span.openingTagRange, span.closingTagRange] }
        guard !tagRanges.isEmpty else { return text }
        let shown = NSMutableString(string: text)
        for tagRange in tagRanges.sorted(by: { firstTag, secondTag in firstTag.location > secondTag.location }) { shown.deleteCharacters(in: tagRange) }
        return shown as String
    }

    /// The text and background colours a span's attributes give in their `style`.
    static func colors(inAttributes attributes: String) -> (text: String?, background: String?) {
        let source = attributes as NSString
        guard let match = stylePattern.firstMatch(in: attributes, range: NSRange(location: 0, length: source.length)) else { return (nil, nil) }
        let valueRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        var textHex: String?, backgroundHex: String?
        for declaration in source.substring(with: valueRange).split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1).map { part in part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            // `background: none` is no background, and takes a `<mark>` its highlight.
            guard parts.count == 2, let hex = parts[0] == "background" && parts[1] == "none" ? "#00000000" : hex(ofCSSColor: parts[1]) else { continue }
            switch parts[0] {
            case "color": textHex = hex
            case "background-color", "background": backgroundHex = hex
            default: continue
            }
        }
        return (textHex, backgroundHex)
    }

    /// The canonical hex of a CSS colour (`#rgb`, `rgb()`, `hsl()`, a name such as `yellow`), read as a tag that only
    /// colours or sizes its text reads it; nil for a theme variable or text CSS would reject.
    public static func hex(ofCSSColor value: String) -> String? {
        ReadingInlineHTMLStyle.colorHex(value.replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespaces))
    }

    /// The span the selection is in: the innermost one whose text holds the cursor, or that holds the whole selection.
    static func span(around selection: NSRange, in spans: [HTMLColorSpan]) -> HTMLColorSpan? {
        spans.filter { span in
            let extent = NSRange(location: span.openingTagRange.location, length: NSMaxRange(span.closingTagRange) - span.openingTagRange.location)
            return selection.location >= span.contentRange.location && NSMaxRange(selection) <= NSMaxRange(span.contentRange)
                && NSLocationInRange(selection.location, extent)
        }.max { firstSpan, secondSpan in firstSpan.depth < secondSpan.depth }
    }

    /// The edit that gives the span the selection is in the text colour `hex`, its other style kept; nil when the
    /// selection is in no colour or background span.
    public static func recoloring(in text: NSString, selection: NSRange, hex: String) -> MarkdownTextEdit? {
        guard let span = span(around: selection, in: spans(in: text)), let canonical = TextColorMarkup.canonicalHex(hex) else { return nil }
        let openingTag = rewrittenOpeningTag(text.substring(with: span.openingTagRange)) { declarations in
            declarations.filter { declaration in property(of: declaration) != "color" } + ["color:\(canonical)"]
        }
        return edit(replacing: span.openingTagRange, with: openingTag, in: text, selection: selection)
    }

    /// The edit that takes the colours out of the span the selection is in: its tags go when colour was all its style,
    /// else only the colour declarations do. Nil when the selection is in no such span.
    public static func removingColor(in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard let span = span(around: selection, in: spans(in: text)) else { return nil }
        var keptDeclarations: [String] = []
        let openingTag = rewrittenOpeningTag(text.substring(with: span.openingTagRange)) { declarations in
            keptDeclarations = declarations.filter { declaration in !["color", "background-color", "background"].contains(property(of: declaration)) }
            return keptDeclarations
        }
        guard keptDeclarations.isEmpty, !openingTag.lowercased().contains("class="), !openingTag.lowercased().contains("id=") else {
            return edit(replacing: span.openingTagRange, with: openingTag, in: text, selection: selection)
        }
        // The whole span goes: its tags, and its text stays.
        let extent = NSRange(location: span.openingTagRange.location, length: NSMaxRange(span.closingTagRange) - span.openingTagRange.location)
        let content = text.substring(with: span.contentRange)
        let shift = span.openingTagRange.length
        let selectionAfter = NSRange(location: max(selection.location - shift, span.openingTagRange.location), length: selection.length)
        return MarkdownTextEdit(range: extent, replacement: content, selectionAfter: selectionAfter)
    }

    private static func property(of declaration: String) -> String {
        declaration.split(separator: ":", maxSplits: 1).first.map { name in name.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
    }

    /// The opening tag with its `style` declarations changed by `change`; the attribute goes when none is left.
    private static func rewrittenOpeningTag(_ tag: String, change: ([String]) -> [String]) -> String {
        let source = tag as NSString
        guard let match = stylePattern.firstMatch(in: tag, range: NSRange(location: 0, length: source.length)) else {
            let declarations = change([])
            return declarations.isEmpty ? tag : source.replacingCharacters(in: NSRange(location: source.length - 1, length: 0),
                                                                             with: " style=\"\(declarations.joined(separator: ";"))\"")
        }
        let valueRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        let declarations = change(source.substring(with: valueRange).split(separator: ";")
            .map { declaration in declaration.trimmingCharacters(in: .whitespaces) }.filter { declaration in !declaration.isEmpty })
        guard !declarations.isEmpty else {
            // The attribute and the space before it go.
            var attributeRange = match.range
            if attributeRange.location > 0, source.substring(with: NSRange(location: attributeRange.location - 1, length: 1)) == " " {
                attributeRange = NSRange(location: attributeRange.location - 1, length: attributeRange.length + 1)
            }
            return source.replacingCharacters(in: attributeRange, with: "")
        }
        return source.replacingCharacters(in: valueRange, with: declarations.joined(separator: ";"))
    }

    private static func edit(replacing range: NSRange, with replacement: String, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let shift = (replacement as NSString).length - range.length
        let selectionAfter = selection.location >= NSMaxRange(range) ? NSRange(location: selection.location + shift, length: selection.length) : selection
        return MarkdownTextEdit(range: range, replacement: replacement, selectionAfter: selectionAfter)
    }
}

/// The constant patterns of `HTMLColorSpans`; `StaticPatternTests` compiles every case.
enum HTMLColorSpansPattern: String, StaticPatternSet {
    /// A closing `</span>` or `</mark>` with its name (group 1), or an opening one with its name and its attributes
    /// (groups 2 and 3). A tag may go over lines, but not over a blank one, where its paragraph ends.
    case tag = #"</(span|mark)\s*>|<(span|mark)((?=\s)(?:[^<>"'\n]++|"(?:[^"\n]++|\n(?!\h*\r?\n))*+"|'(?:[^'\n]++|\n(?!\h*\r?\n))*+'|\n(?!\h*\r?\n))*+)?>"#
    /// A `style` attribute, its value in double (group 1) or single (group 2) quotes.
    case style = #"style\s*=\s*(?:"([^"]*)"|'([^']*)')"#

    var options: NSRegularExpression.Options { [.caseInsensitive] }
}
