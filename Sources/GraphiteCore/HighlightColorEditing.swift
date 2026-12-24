/**
 * File: HighlightColorEditing.swift
 * ---------------------------------
 * Layer: Core
 * Description: Giving a highlight a colour from the keyboard and the menus: the selection or the word wrapped in
 *              `==🔴…==`, the highlight the cursor is in recoloured or taken away, and the highlight found around the
 *              cursor with its colour.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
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

    /// The highlight that is all of `range`, with its markers.
    static func highlight(at range: NSRange, in text: NSString) -> Highlight? {
        highlights(in: text, range: text.lineRange(for: range)).first { highlight in highlight.range == range }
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
        if let empty = emptyColoredHighlight(around: clampedSelection, in: text) {
            // Chosen again before anything was typed: the markers go, or take the other colour.
            let newOpening = empty.color == color ? "" : opening
            return MarkdownTextEdit(range: empty.range, replacement: newOpening.isEmpty ? "" : newOpening + "==",
                                    selectionAfter: NSRange(location: empty.range.location + newOpening.utf16.count, length: 0))
        }
        let selectionWithMarkup = MarkdownEditing.selectionTakingMarkup("==", in: text, selection: clampedSelection)
        let selection = MarkdownEditing.selectionTakingCutElements("==", in: text, selection: selectionWithMarkup)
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
        if let joined = MarkdownEditing.joiningMarkupCutByTheSelection("==", opening: opening, in: text, selection: selection) { return joined }
        // A word of a link's address, a wikilink or code takes all of it.
        let highlightedRange = selection.length > 0 ? selection : MarkdownEditing.selectionTakingCutElements(
            "==", in: text, selection: MarkdownEditing.wordRange(at: selection.location, in: text) ?? selection)
        let innerText = textWithHighlightsJoined(in: highlightedRange, of: text, opening: opening)
        let replacement = opening + innerText + "=="
        // A selection stays on its text; a cursor stays where it was in the word, or inside the empty highlight.
        let selectionAfter = selection.length > 0
            ? NSRange(location: highlightedRange.location + opening.utf16.count, length: innerText.utf16.count)
            : NSRange(location: selection.location + opening.utf16.count, length: 0)
        return MarkdownTextEdit(range: highlightedRange, replacement: replacement, selectionAfter: selectionAfter)
    }

    /// The `==🔴==` with the cursor before its closing marker, as a colour chosen at no word writes it: no highlight yet.
    private static func emptyColoredHighlight(around cursor: NSRange, in text: NSString) -> (range: NSRange, color: HighlightColor)? {
        guard cursor.length == 0, cursor.location + 2 <= text.length,
              text.substring(with: NSRange(location: cursor.location, length: 2)) == "==" else { return nil }
        for color in HighlightColor.allCases {
            let opening = "==" + color.emoji, start = cursor.location - opening.utf16.count
            guard start >= 0, text.compare(opening, options: .literal, range: NSRange(location: start, length: opening.utf16.count)) == .orderedSame
            else { continue }
            return (NSRange(location: start, length: opening.utf16.count + 2), color)
        }
        return nil
    }

    /// A highlight ends with its line, so over several lines each line's text gets its own, a highlight cut by the
    /// selection's end taken whole. When all of them have the colour already, it is taken off.
    private static func highlighting(_ phrases: [NSRange], in text: NSString, selection: NSRange, color: HighlightColor?, opening: String) -> MarkdownTextEdit {
        let highlights = highlights(in: text, range: text.lineRange(for: selection))
        let wholePhrases = phrases.compactMap { phrase -> NSRange? in
            let (line, phraseInLine) = MarkdownEditing.lineAlone(of: phrase, in: text)
            let withoutCuts = MarkdownEditing.selectionTakingCutElements("==", in: line, selection: phraseInLine)
            guard withoutCuts.length > 0 else { return nil }
            let wholePhrase = MarkdownEditing.moved(withoutCuts, by: phrase.location - phraseInLine.location)
            return highlights.filter { highlight in NSIntersectionRange(highlight.range, wholePhrase).length > 0 }
                .reduce(wholePhrase) { whole, highlight in NSUnionRange(whole, highlight.range) }
        }
        let removes = wholePhrases.allSatisfy { phrase in highlights.contains { highlight in highlight.range == phrase && highlight.color == color } }
        return MarkdownEditing.edit(rewriting: wholePhrases, in: text, selection: selection) { phrase in
            let (line, phraseInLine) = MarkdownEditing.lineAlone(of: phrase, in: text)
            if removes, let removed = highlight(at: phraseInLine, in: line) {
                return MarkdownEditing.contentWithoutPhrase(phraseInLine, content: removed.contentRange, marker: "==", in: line).content
            }
            return opening + textWithHighlightsJoined(in: phraseInLine, of: line, opening: opening) + "=="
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
                 .math, .quote, .calloutTitle, .listMarker, .taskMarker, .subpathSeparator, .frontmatter, .horizontalRule, .footnote, .comment:
                continue
            }
        }
        return contentSpans.map { content, element, color in
            Highlight(range: element, openingMarkerRange: NSRange(location: element.location, length: content.location - element.location),
                      contentRange: content, color: color)
        }
    }

    private static func removing(_ highlight: Highlight, in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        MarkdownEditing.removingPhrase(highlight.range, content: highlight.contentRange, marker: "==", selection: selection, in: text)
    }

    /// Whether `style` is a highlight's, in the theme's colour or another.
    static func isHighlight(_ style: MarkdownStyle) -> Bool {
        if case .coloredHighlight = style { return true }
        return style == .highlight
    }

    /// The text of `range` for one highlight that begins with `opening`: the markers of the highlights wholly inside it are
    /// taken out, but in the text of a link.
    private static func textWithHighlightsJoined(in range: NSRange, of text: NSString, opening: String) -> String {
        let joinedMarkers = MarkdownEditing.markersOfPhrases("==", in: range, of: text)
        return MarkdownEditing.phraseContent(of: range, without: joinedMarkers, opening: opening, marker: "==", in: text)
    }

    private static func clamped(_ selection: NSRange, in text: NSString) -> NSRange {
        let location = min(max(selection.location, 0), text.length)
        return NSRange(location: location, length: min(max(selection.length, 0), text.length - location))
    }
}
