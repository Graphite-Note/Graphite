/**
 * File: MarkdownEditingLoneMarkers.swift
 * --------------------------------------
 * Layer: Core
 * Description: Bold, strikethrough, highlight and the like around text that holds their marker standing alone, as `2**3` does,
 *              and over a selection that cuts a link: the text keeps every character that shows, and pressed again the button
 *              gives it back.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

extension MarkdownEditing {
    private static let backslash = unichar(UInt8(ascii: "\\"))
    /// The attributes of a tag are no text.
    private static let htmlTag = MarkdownStyleScannerPattern.htmlTag.compiled()

    /// What a backslash before it makes text, in Markdown: ASCII punctuation.
    private static let escapablePunctuation = Set("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".utf16)

    // MARK: Markers that stand alone

    /// What to write between the markers of a phrase made of `range`: its text without `markers`, those of the phrases that
    /// join it, as it is where that reads as one phrase, as `**a ** b**` does; else with a backslash before each of the
    /// marker's characters that stands alone in it, since `**2**3**` ends at its second marker. Where neither makes a phrase,
    /// in code for one, nothing is added.
    static func phraseContent(of range: NSRange, without markers: [NSRange], opening: String, marker: String, in text: NSString) -> String {
        let content = textOf(range, in: text, without: markers)
        guard let markerUnit = marker.utf16.first, delimitedStyle(of: marker).map({ style in style != .inlineCode && style != .math }) == true,
              content.utf16.contains(markerUnit),
              !isPhrase(content, opening: opening, marker: marker, replacing: range, in: text) else { return content }
        let loneMarkers = placesOfLoneMarkers(markerUnit, in: range, of: text)
        // Italic text in the selection keeps its asterisks, as in `*one *two* three*`, unless that is no phrase.
        let inner = marker.utf16.count == 1 ? markersOfPhrases(marker, in: range, of: text) : []
        let candidates = [(inner, []), (markers, loneMarkers), (inner, loneMarkers)].map { removed, escaped in
            textOf(range, in: text, without: removed, escaping: escaped)
        }
        return candidates.first { candidate in
            candidate != content && isPhrase(candidate, opening: opening, marker: marker, replacing: range, in: text)
        } ?? content
    }

    /// The text of a phrase whose markers go away, without the backslashes `phraseContent` gave it, and where they were in
    /// it. Backslashes it would not have written stay: those that do nothing for the phrase, and those without which the
    /// text would read otherwise. One the writer put where it would is taken for its own, and the text shows the same.
    static func contentWithoutPhrase(_ phrase: NSRange, content contentRange: NSRange, marker: String,
                                     in text: NSString) -> (content: String, removedPlaces: [Int]) {
        let content = text.substring(with: contentRange)
        let written = content as NSString
        guard let markerUnit = marker.utf16.first, content.contains("\\") else { return (content, []) }
        var places: [Int] = []
        var location = 0
        while location < written.length - 1 {
            guard written.character(at: location) == backslash else { location += 1; continue }
            if written.character(at: location + 1) == markerUnit { places.append(location) }
            location += 2
        }
        guard !places.isEmpty else { return (content, []) }
        let unescaped = NSMutableString(string: content)
        for place in places.reversed() { unescaped.deleteCharacters(in: NSRange(location: place, length: 1)) }
        guard !startsAnotherBlock(unescaped, inPlaceOf: phrase, in: text) else { return (content, []) }
        let withoutPhrase = text.replacingCharacters(in: phrase, with: unescaped as String) as NSString
        let opening = text.substring(with: NSRange(location: phrase.location, length: contentRange.location - phrase.location))
        let writtenAgain = phraseContent(of: NSRange(location: phrase.location, length: unescaped.length), without: [], opening: opening, marker: marker,
                                         in: withoutPhrase)
        return writtenAgain == content ? (unescaped as String, places) : (content, [])
    }

    /// Whether `unescaped` in place of `phrase` would begin its line as a list item or a rule: the backslash of `\* required`
    /// is the writer's then, as the button leaves the marker a line begins with outside. A line of nothing but `*` or `_` is
    /// an empty item or a rule.
    private static func startsAnotherBlock(_ unescaped: NSString, inPlaceOf phrase: NSRange, in text: NSString) -> Bool {
        let line = text.lineRange(for: phrase)
        guard phrase.location <= line.location + markerLength(of: text.substring(with: line)) else { return false }
        let textAfter = text.substring(with: NSRange(location: NSMaxRange(phrase), length: NSMaxRange(line) - NSMaxRange(phrase)))
        let lineAfterwards = (unescaped as String) + textAfter.trimmingCharacters(in: .newlines)
        return MarkdownTableSyntax.startsAnotherBlock(lineAfterwards)
            || lineAfterwards.allSatisfy { character in character == "*" || character == "_" || character.isWhitespace }
    }

    /// The edit that takes a phrase's markers away, the cursor or the selection kept on its text.
    static func removingPhrase(_ phrase: NSRange, content contentRange: NSRange, marker: String, selection: NSRange, in text: NSString) -> MarkdownTextEdit {
        let (content, removedPlaces) = contentWithoutPhrase(phrase, content: contentRange, marker: marker, in: text)
        let markersLength = phrase.length - contentRange.length
        func placeAfter(_ location: Int) -> Int {
            if location <= phrase.location { return location }
            if location >= NSMaxRange(phrase) { return location - markersLength - removedPlaces.count }
            let placeInContent = min(max(location - contentRange.location, 0), contentRange.length)
            return phrase.location + placeInContent - removedPlaces.count { place in place < placeInContent }
        }
        let start = placeAfter(selection.location)
        return MarkdownTextEdit(range: phrase, replacement: content,
                                selectionAfter: NSRange(location: start, length: placeAfter(NSMaxRange(selection)) - start))
    }

    /// Whether the marker's characters right around `contentRange` can be a phrase's: text beside spaces, as in `* a *`, has
    /// none, and neither has a character after a backslash. Without text they can be: an empty pair is one the button wrote.
    static func canBePhraseContent(_ contentRange: NSRange, in text: NSString) -> Bool {
        let content = text.substring(with: contentRange)
        guard let first = content.unicodeScalars.first, let last = content.unicodeScalars.last,
              !content.unicodeScalars.allSatisfy(CharacterSet.whitespaces.contains) else { return true }
        return !CharacterSet.whitespaces.contains(first) && !CharacterSet.whitespaces.contains(last) && !isEscaped(NSMaxRange(contentRange), in: text)
    }

    /// Whether `content` between the markers, in the place of `range`, is one phrase of that markup.
    private static func isPhrase(_ content: String, opening: String, marker: String, replacing range: NSRange, in text: NSString) -> Bool {
        let phrase = opening + content + marker
        let written = text.replacingCharacters(in: range, with: phrase) as NSString
        return isWholePhrase(marker, at: NSRange(location: range.location, length: phrase.utf16.count), in: written)
    }

    /// Where a `markerUnit` in `range` is text: not a marker, not escaped already, and not in code, a formula, a link, an
    /// HTML tag or the marks of a coloured text.
    private static func placesOfLoneMarkers(_ markerUnit: unichar, in range: NSRange, of text: NSString) -> [Int] {
        var otherPlaces = IndexSet()
        for span in MarkdownStyleScanner.spans(in: text, range: range) {
            switch span.style {
            case .inlineCode, .codeBlock, .math, .link, .embed, .footnote, .frontmatter:
                let element = span.inlineElementRange ?? span.range
                otherPlaces.insert(integersIn: element.location..<NSMaxRange(element))
            case .concealableMarker, .syntaxMarker, .listMarker, .taskMarker, .horizontalRule:
                otherPlaces.insert(integersIn: span.range.location..<NSMaxRange(span.range))
            case .heading, .strong, .emphasis, .strikethrough, .highlight, .coloredHighlight, .tag, .quote, .calloutTitle, .subpathSeparator, .comment:
                continue
            }
        }
        for mark in colorMarkers(onLineOf: range, in: text).map({ mark in withTildesOutside(mark, in: text) }) {
            otherPlaces.insert(integersIn: mark.location..<NSMaxRange(mark))
        }
        if text.range(of: "<", options: .literal, range: range).location != NSNotFound {
            for tag in htmlTag.matches(in: text as String, range: range).map(\.range) { otherPlaces.insert(integersIn: tag.location..<NSMaxRange(tag)) }
        }
        return (range.location..<NSMaxRange(range)).filter { location in
            text.character(at: location) == markerUnit && !otherPlaces.contains(location) && !isEscaped(location, in: text)
        }
    }

    // MARK: Selections that cut an element

    /// `selection` with each link, embed, tag, code, formula and phrase it cuts taken in whole: markers written between a link's
    /// words, or in a phrase that ends before they do, would show and take the link or the phrase apart. A part of a link's
    /// text, and of a phrase's, is no cut. Phrases in the markup of `marker` are left to `joiningMarkupCutByTheSelection`.
    /// The marks of a coloured text go as `selectionInsideColorMarkers` says, so of a selection of them alone nothing is left.
    /// For a colour itself, whose markers no style is written with, and a comment, `marker` is `~={`.
    static func selectionTakingCutElements(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        guard selection.length > 0 else { return selectionInsideColorMarkers(marker, in: text, selection: selection) }
        let style = delimitedStyle(of: marker)
        guard NSMaxRange(selection) <= text.length, style != nil || marker == "~={",
              style != .inlineCode, style != .math else { return selectionTakingCutLinks(marker, in: text, selection: selection) }
        // Read alone, as `lineAlone` says: in a long note each of the reads below would begin at its first line.
        let lineRange = text.lineRange(for: selection)
        if lineRange.length < text.length {
            guard !isInCodeOrFrontmatter(lineStart: lineRange.location, in: text) else { return selection }
            let line = text.substring(with: lineRange) as NSString
            let taken = selectionTakingCutElements(marker, in: line, selection: moved(selection, by: -lineRange.location))
            return moved(taken, by: lineRange.location)
        }
        let spans = MarkdownStyleScanner.spans(in: text, range: selection)
        func isOwnMarkup(_ span: MarkdownStyleSpan) -> Bool {
            guard span.style == style || style == .highlight && HighlightColorEditing.isHighlight(span.style),
                  let whole = span.inlineElementRange else { return false }
            return text.character(at: whole.location) == marker.utf16.first
        }
        // A phrase that is all of the selection is taken off, whatever crosses its markers.
        guard !spans.contains(where: { span in isOwnMarkup(span) && (span.inlineElementRange == selection || span.range == selection) }) else { return selection }
        // `***both***` is bold and italic in one element.
        let ownElements = spans.filter(isOwnMarkup).compactMap(\.inlineElementRange)
        let elements = spans.compactMap { span -> (whole: NSRange, content: NSRange?)? in
            guard let whole = span.inlineElementRange, NSIntersectionRange(whole, selection).length > 0 else { return nil }
            switch span.style {
            case .link:
                // Only a Markdown link's text has markup of its own; a wikilink's and an address's do not.
                let hasMarkup = span.range != whole && text.character(at: whole.location + 1) != unichar(UInt8(ascii: "["))
                return hasMarkup ? (whole, span.range) : (withAngleBrackets(whole, in: text), nil)
            case .embed, .inlineCode, .math, .tag: return (whole, nil)
            // `^[text]` has markup of its own, the label of `[^label]` has none.
            case .footnote: return (whole, text.character(at: whole.location) == unichar(UInt8(ascii: "^")) ? span.range : nil)
            case .strong, .emphasis, .strikethrough, .highlight, .coloredHighlight:
                return ownElements.contains(whole) ? nil : (whole, span.range)
            case .heading, .syntaxMarker, .concealableMarker, .codeBlock, .quote, .calloutTitle, .listMarker, .taskMarker, .subpathSeparator,
                 .frontmatter, .horizontalRule, .comment:
                return nil
            }
        }
        // A backslash and the character after it are one: `\` right before a marker would make the marker text.
        let start = isEscaped(selection.location, in: text) ? selection.location - 1 : selection.location
        let extended = extending(NSRange(location: start, length: endBesideABackslash(of: selection, in: text) - start), overCut: elements)
        let phrase = withoutLoneMarkerAtItsEnd(marker, in: text, selection: marker == "==" ? withoutColorEmojiAtItsStart(extended, in: text) : extended)
        return selectionInsideColorMarkers(marker, in: text, selection: phrase)
    }

    /// The style a marker writes, for finding a span of it around the cursor.
    static func delimitedStyle(of marker: String) -> MarkdownStyle? {
        switch marker {
        case "**", "__": .strong
        case "*", "_": .emphasis
        case "~~": .strikethrough
        case "==": .highlight
        case "`": .inlineCode
        case "$": .math
        default: nil
        }
    }

    /// The edit that changes nothing, when `wrappedText` between two of `marker` is only more of the marker's own characters and
    /// so no phrase: `~` between `~~` and `~~` is a run of five, which strikes nothing and grew with each press.
    static func leavingMarkersAlone(_ wrappedText: String, between marker: String, at range: NSRange, selection: NSRange,
                                    in text: NSString) -> MarkdownTextEdit? {
        guard range.length > 0, delimitedStyle(of: marker) != nil, wrappedText.utf16.allSatisfy({ unit in unit == marker.utf16.first }) else { return nil }
        let wrapped = marker + wrappedText + marker
        guard !isWholePhrase(marker, at: NSRange(location: range.location, length: wrapped.utf16.count),
                             in: text.replacingCharacters(in: range, with: wrapped) as NSString) else { return nil }
        return MarkdownTextEdit(range: NSRange(location: range.location, length: 0), replacement: "", selectionAfter: selection)
    }

    /// `selection` with each link, embed, footnote, code and formula taken in whole that one of its ends cuts: a comment, code
    /// or a formula written into an address leads elsewhere, and in code it is text. Phrases it cuts stay as they are, and so
    /// does a link that holds `marker` already, from which a press takes it off again.
    static func selectionTakingCutLinks(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return selection }
        let ownStyle = delimitedStyle(of: marker)
        return [selection.location, NSMaxRange(selection)].reduce(selection) { taken, end in
            let (line, endInLine) = lineAlone(of: NSRange(location: end, length: 0), in: text)
            let lineStart = end - endInLine.location
            let selectionInLine = moved(selection, by: -lineStart)
            let extended = MarkdownStyleScanner.spans(in: line, range: NSRange(location: 0, length: line.length)).reduce(taken) { taken, span in
                guard span.style != ownStyle, let whole = span.inlineElementRange, whole.location < endInLine.location, endInLine.location < NSMaxRange(whole),
                      !line.substring(with: whole).contains(marker) else { return taken }
                // The words shown for a link have markup of their own, but not those of a wikilink.
                let isInItsWords = span.range != whole && NSIntersectionRange(span.range, selectionInLine) == selectionInLine
                if span.style == .link {
                    if isInItsWords, line.character(at: whole.location + 1) != unichar(UInt8(ascii: "[")) { return taken }
                    return NSUnionRange(taken, moved(withAngleBrackets(whole, in: line), by: lineStart))
                }
                if span.style == .footnote, isInItsWords, line.character(at: whole.location) == unichar(UInt8(ascii: "^")) { return taken }
                // `$$` alone is a line of a formula over several lines.
                if span.style == .math, whole.length <= 2 { return taken }
                return [.embed, .footnote, .inlineCode, .math].contains(span.style) ? NSUnionRange(taken, moved(whole, by: lineStart)) : taken
            }
            // Asked last, as it reads the note from its first line.
            return extended == taken || isInCodeOrFrontmatter(lineStart: lineStart, in: text) ? taken : extended
        }
    }

    /// An address with the `<` and `>` around it, which make it a link: a marker between them and the address would end it.
    private static func withAngleBrackets(_ address: NSRange, in text: NSString) -> NSRange {
        guard address.location > 0, NSMaxRange(address) < text.length, text.character(at: address.location - 1) == unichar(UInt8(ascii: "<")),
              text.character(at: NSMaxRange(address)) == unichar(UInt8(ascii: ">")) else { return address }
        return NSRange(location: address.location - 1, length: address.length + 2)
    }

    /// `selection` with the whole of each element it cuts; an element whose text holds all of the selection is not cut.
    private static func extending(_ selection: NSRange, overCut elements: [(whole: NSRange, content: NSRange?)]) -> NSRange {
        var extended = selection
        while let cut = elements.first(where: { element in
            NSIntersectionRange(element.whole, extended).length > 0 && NSIntersectionRange(element.whole, extended) != element.whole
                && element.content.map { content in NSIntersectionRange(content, extended) != extended } ?? true
        }) { extended = NSUnionRange(extended, cut.whole) }
        return extended
    }

    /// Where a phrase made of `selection` ends when a backslash stands at that end, which would make the closing marker text:
    /// after the character it escapes, or before a backslash that is text itself, as the one of a line break is.
    private static func endBesideABackslash(of selection: NSRange, in text: NSString) -> Int {
        var end = NSMaxRange(selection)
        guard isEscaped(end, in: text) else { return end }
        if end < text.length, escapablePunctuation.contains(text.character(at: end)) { return end + 1 }
        let textBefore = text.substring(with: NSRange(location: selection.location, length: selection.length - 1))
        guard textBefore.contains(where: { character in !character.isWhitespace }) else { return end }
        end -= 1
        while text.character(at: end - 1) == 0x20 || text.character(at: end - 1) == 0x09 { end -= 1 }
        return end
    }

    /// `selection` without the colour emoji it begins with, as in "🔴 Urgent": right after the opening `==` the emoji would
    /// be the highlight's colour, hidden, and go with the markers at the next press.
    private static func withoutColorEmojiAtItsStart(_ selection: NSRange, in text: NSString) -> NSRange {
        let isHighlightsColor = selection.location >= 2 && text.substring(with: NSRange(location: selection.location - 2, length: 2)) == "=="
        guard !isHighlightsColor else { return selection }
        let selectedText = text.substring(with: selection)
        guard selectedText.first.map(HighlightColor.isColorEmoji) == true else { return selection }
        let remainingText = selectedText.drop { character in HighlightColor.isColorEmoji(character) || character == " " || character == "\t" }
        guard !remainingText.isEmpty else { return selection }
        let length = remainingText.utf16.count
        return NSRange(location: NSMaxRange(selection) - length, length: length)
    }

    /// `selection` without the `==`, `=` or `~~` that stands alone at its end, as in "a ==": with the closing marker right
    /// after it, it would be no highlight, with a backslash or without.
    private static func withoutLoneMarkerAtItsEnd(_ marker: String, in text: NSString, selection: NSRange) -> NSRange {
        guard marker == "==" || marker == "~~", let markerUnit = marker.utf16.first else { return selection }
        var end = NSMaxRange(selection)
        while end > selection.location, text.character(at: end - 1) == markerUnit || text.character(at: end - 1) == backslash { end -= 1 }
        while end > selection.location, text.character(at: end - 1) == 0x20 || text.character(at: end - 1) == 0x09 { end -= 1 }
        let trimmed = NSRange(location: selection.location, length: end - selection.location)
        let cutEnd = NSRange(location: end, length: NSMaxRange(selection) - end)
        let cutText = text.substring(with: cutEnd).replacingOccurrences(of: "\\", with: "")
        guard trimmed.length > 0, cutText.utf16.contains(markerUnit), cutText.first?.isWhitespace == true || holdsMarker(marker, in: cutText),
              !endsPhrase(marker, at: NSMaxRange(selection), in: text) else { return selection }
        return trimmed
    }

    /// `range` with the asterisks that stand alone right beside it, as those of `x**2` beside its "x": written against them,
    /// the markers would make one longer run, which is no marker. In the phrase they are text (`phraseContent`).
    static func rangeTakingLoneMarkersBeside(_ range: NSRange, marker: String, in text: NSString) -> NSRange {
        guard range.length > 0, let markerUnit = marker.utf16.first,
              delimitedStyle(of: marker) == .strong || delimitedStyle(of: marker) == .emphasis else { return range }
        var start = range.location, end = NSMaxRange(range)
        guard !text.substring(with: range).utf16.allSatisfy({ unit in unit == markerUnit }) else { return range }
        while start > 0, text.character(at: start - 1) == markerUnit { start -= 1 }
        while end < text.length, text.character(at: end) == markerUnit { end += 1 }
        if isEscaped(start, in: text) { start = range.location }
        let extended = NSRange(location: start, length: end - start)
        guard extended != range else { return range }
        let isMarkup = MarkdownStyleScanner.spans(in: text, range: extended).contains { span in
            span.style == .concealableMarker && NSIntersectionRange(span.range, extended).length > 0 && NSIntersectionRange(span.range, range).length == 0
        }
        let content = phraseContent(of: extended, without: [], opening: marker, marker: marker, in: text)
        return !isMarkup && content != text.substring(with: extended) ? extended : range
    }
}
