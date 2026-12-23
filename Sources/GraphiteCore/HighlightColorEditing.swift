/**
 * File: HighlightColorEditing.swift
 * ---------------------------------
 * Layer: Core
 * Description: Giving a highlight a colour from the keyboard and the menus: the selection or the word wrapped in
 *              `==🔴…==`, the highlight the cursor is in recoloured or taken away, and the highlight found around the
 *              cursor with its colour.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// A highlight's colour as the Aa panel, the iPad's keyboard row and the menus write it: the colour's emoji right after
/// the opening `==` (`HighlightColor`), nothing for the theme's own highlight colour.
public enum HighlightColorEditing {
    /// A highlight of the note, as the editor's scanner finds it.
    public struct Highlight: Equatable, Sendable {
        /// The whole highlight, from its opening `==` to its closing one.
        public let range: NSRange
        /// The opening `==` with its colour emoji.
        public let openingMarkerRange: NSRange
        /// The highlighted text, between the markers.
        public let contentRange: NSRange
        /// Nil for a highlight in the theme's colour.
        public let color: HighlightColor?
    }

    /// The highlight the cursor is inside, or the whole selection is in; nil outside any highlight. A cursor just
    /// before the opening `==` or after the closing one is outside it.
    public static func highlight(around unclampedSelection: NSRange, in text: NSString) -> Highlight? {
        let selection = clamped(unclampedSelection, in: text)
        let lineRange = text.lineRange(for: NSRange(location: selection.location, length: 0))
        return highlights(in: text, range: lineRange).first { highlight in
            let range = highlight.range
            guard selection.length > 0 else { return selection.location > range.location && selection.location < NSMaxRange(range) }
            return selection.location >= range.location && NSMaxRange(selection) <= NSMaxRange(range)
        }
    }

    /// The edit that gives the selection, or the word at the cursor, a highlight in `color` (nil for the theme's own).
    /// Inside a highlight it changes that highlight's colour, or takes the highlight away when it has that colour
    /// already, as the Highlight key takes a highlight away. With no word at the cursor, an empty highlight is written
    /// with the cursor inside it, ready for typing. Highlights inside the selection join the new one.
    public static func highlighting(in text: NSString, selection unclampedSelection: NSRange, color: HighlightColor?) -> MarkdownTextEdit {
        let clampedSelection = clamped(unclampedSelection, in: text)
        let opening = "==" + (color?.emoji ?? "")
        if let phrases = MarkdownEditing.phrases(ofLinesIn: clampedSelection, in: text) {
            return highlighting(phrases, in: text, selection: clampedSelection, color: color, opening: opening)
        }
        let selection = MarkdownEditing.selectionTakingMarkup("==", in: text, selection: clampedSelection)
        if let highlight = highlight(around: selection, in: text) {
            if highlight.color == color { return removing(highlight, in: text, selection: selection) }
            let shift = opening.utf16.count - highlight.openingMarkerRange.length
            // Both ends stay on the highlighted text: an end that was in a marker goes to the text's nearest edge, so
            // choosing a second colour finds this highlight again instead of wrapping what follows it.
            let content = highlight.contentRange
            let start = min(max(selection.location, content.location), NSMaxRange(content))
            let end = min(max(NSMaxRange(selection), start), NSMaxRange(content))
            return MarkdownTextEdit(range: highlight.openingMarkerRange, replacement: opening,
                                    selectionAfter: NSRange(location: start + shift, length: end - start))
        }
        let highlightedRange = selection.length > 0 ? selection : (MarkdownEditing.wordRange(at: selection.location, in: text) ?? selection)
        let innerText = textWithoutHighlights(in: highlightedRange, of: text)
        let replacement = opening + innerText + "=="
        // A selection stays on its text; a cursor stays where it was in the word, or inside the empty highlight.
        let selectionAfter = selection.length > 0
            ? NSRange(location: highlightedRange.location + opening.utf16.count, length: innerText.utf16.count)
            : NSRange(location: selection.location + opening.utf16.count, length: 0)
        return MarkdownTextEdit(range: highlightedRange, replacement: replacement, selectionAfter: selectionAfter)
    }

    /// A highlight ends with its line, so over several lines each line's text gets its own, a highlight cut by the
    /// selection's end taken whole. When all of them have the colour already, it is taken off.
    private static func highlighting(_ phrases: [NSRange], in text: NSString, selection: NSRange, color: HighlightColor?, opening: String) -> MarkdownTextEdit {
        let highlights = highlights(in: text, range: text.lineRange(for: selection))
        let wholePhrases = phrases.map { phrase in
            highlights.filter { highlight in NSIntersectionRange(highlight.range, phrase).length > 0 }
                .reduce(phrase) { whole, highlight in NSUnionRange(whole, highlight.range) }
        }
        let removes = wholePhrases.allSatisfy { phrase in highlights.contains { highlight in highlight.range == phrase && highlight.color == color } }
        return MarkdownEditing.edit(rewriting: wholePhrases, in: text, selection: selection) { phrase in
            let content = textWithoutHighlights(in: phrase, of: text)
            return removes ? content : opening + content + "=="
        }
    }

    /// The edit that takes away the highlight the cursor or the selection is in, coloured or not, so Highlight (⇧⌘H, the
    /// keyboard's Highlight key) and the menus' Remove Highlight take off the whole highlight also when a part of its text
    /// is selected; nil outside a highlight.
    static func removingHighlight(around selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard let highlight = highlight(around: selection, in: text) else { return nil }
        return removing(highlight, in: text, selection: clamped(selection, in: text))
    }

    /// The highlights of `range`'s lines, with their colours.
    static func highlights(in text: NSString, range: NSRange) -> [Highlight] {
        var contentSpans: [(content: NSRange, element: NSRange, color: HighlightColor?)] = []
        for span in MarkdownStyleScanner.spans(in: text, range: range) {
            guard let element = span.inlineElementRange else { continue }
            switch span.style {
            case .highlight: contentSpans.append((span.range, element, nil))
            case .coloredHighlight(let color): contentSpans.append((span.range, element, color))
            case .heading, .syntaxMarker, .concealableMarker, .strong, .emphasis, .strikethrough, .inlineCode, .codeBlock, .link, .embed, .tag,
                 .math, .quote, .calloutTitle, .listMarker, .taskMarker, .subpathSeparator, .frontmatter, .horizontalRule, .footnote:
                continue
            }
        }
        return contentSpans.map { content, element, color in
            Highlight(range: element, openingMarkerRange: NSRange(location: element.location, length: content.location - element.location),
                      contentRange: content, color: color)
        }
    }

    private static func removing(_ highlight: Highlight, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        let content = text.substring(with: highlight.contentRange)
        let start = place(selection.location, outside: highlight)
        let end = place(NSMaxRange(selection), outside: highlight)
        return MarkdownTextEdit(range: highlight.range, replacement: content, selectionAfter: NSRange(location: start, length: max(end - start, 0)))
    }

    /// Where `location` is once `highlight`'s markers are gone: a place in a marker goes to the text's nearest edge.
    private static func place(_ location: Int, outside highlight: Highlight) -> Int {
        let openingLength = highlight.openingMarkerRange.length
        let closingLength = NSMaxRange(highlight.range) - NSMaxRange(highlight.contentRange)
        if location <= highlight.range.location { return location }
        if location >= NSMaxRange(highlight.range) { return location - openingLength - closingLength }
        return min(max(location, highlight.contentRange.location), NSMaxRange(highlight.contentRange)) - openingLength
    }

    /// The text of `range` with the markers of the highlights wholly inside it taken out.
    static func textWithoutHighlights(in range: NSRange, of text: NSString) -> String {
        guard range.length >= 4, text.substring(with: range).contains("==") else { return text.substring(with: range) }
        let inner = highlights(in: text, range: text.lineRange(for: range)).filter { highlight in
            highlight.range.location >= range.location && NSMaxRange(highlight.range) <= NSMaxRange(range)
        }
        let output = NSMutableString(string: text.substring(with: range))
        for highlight in inner.reversed() {
            output.replaceCharacters(in: NSRange(location: highlight.range.location - range.location, length: highlight.range.length),
                                     with: text.substring(with: highlight.contentRange))
        }
        return output as String
    }

    private static func clamped(_ selection: NSRange, in text: NSString) -> NSRange {
        let location = min(max(selection.location, 0), text.length)
        return NSRange(location: location, length: min(max(selection.length, 0), text.length - location))
    }
}
