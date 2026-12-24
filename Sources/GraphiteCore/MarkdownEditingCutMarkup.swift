/**
 * File: MarkdownEditingCutMarkup.swift
 * ------------------------------------
 * Layer: Core
 * Description: Bold, italic, highlight and the like over a selection that begins or ends inside a phrase in that markup:
 *              the phrase and the selection become one.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation

extension MarkdownEditing {
    /// `marker` around the selection and the phrases in that markup its ends are in, as one phrase: `**one two** three` with
    /// "two three" selected becomes `**one two three**`. A marker written inside the phrase would end it there, and the
    /// asterisks left over would show. Bold italic keeps its other style where it was: made bold, `***one two*** three` becomes
    /// `***one two* three**`. A phrase right beside the selection joins it too. Nil when the selection cuts no such
    /// phrase, or one written with other markers, as `__one__` is.
    ///
    /// - Parameter opening: What the phrase begins with, a coloured highlight's `==` and emoji; nil for the marker, and for a
    ///   highlight the opening the cut one has.
    static func joiningMarkupCutByTheSelection(_ marker: String, opening: String? = nil, in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return nil }
        let phrases = markedPhrases(marker, in: text, range: text.lineRange(for: selection))
        let cutPhrases = phrases.filter { phrase in
            guard NSIntersectionRange(phrase.range, selection).length > 0 else {
                // `**one**` and `**two**` right beside each other would make one run of four asterisks, which is no marker.
                return marker != "==" && phrase.hasTheMarker
                    && (NSMaxRange(phrase.range) == selection.location || phrase.range.location == NSMaxRange(selection))
            }
            let both = NSUnionRange(phrase.range, selection)
            return both != phrase.range && both != selection
        }
        guard let firstCut = cutPhrases.first, cutPhrases.allSatisfy(\.hasTheMarker) else { return nil }
        let joinedRange = cutPhrases.reduce(selection) { joined, phrase in NSUnionRange(joined, phrase.range) }
        let links = linkRanges(in: text, range: joinedRange)
        let joinedPhrases = phrases.filter { phrase in
            phrase.hasTheMarker && NSIntersectionRange(phrase.range, joinedRange) == phrase.range && !isInside(phrase.range, anyOf: links)
        }
        let openingLength = firstCut.contentRange.location - firstCut.range.location
        let opening = opening ?? text.substring(with: NSRange(location: firstCut.range.location, length: openingLength))
        let joinedMarkers = joinedPhrases.flatMap { phrase in markerRanges(of: phrase.range, content: phrase.contentRange) }
        let content = phraseContent(of: joinedRange, without: joinedMarkers, opening: opening, marker: marker, in: text)
        return MarkdownTextEdit(range: joinedRange, replacement: opening + content + marker,
                                selectionAfter: NSRange(location: joinedRange.location + opening.utf16.count, length: content.utf16.count))
    }

    /// `range` with the phrases in that markup it cuts taken in whole.
    static func includingCutPhrases(_ marker: String, around range: NSRange, in text: NSString) -> NSRange {
        markedPhrases(marker, in: text, range: text.lineRange(for: range))
            .filter { phrase in phrase.hasTheMarker && NSIntersectionRange(phrase.range, range).length > 0 }
            .reduce(range) { whole, phrase in NSUnionRange(whole, phrase.range) }
    }

    /// Where the markers of a phrase are, the opening one and the closing one.
    static func markerRanges(of phrase: NSRange, content: NSRange) -> [NSRange] {
        [NSRange(location: phrase.location, length: content.location - phrase.location),
         NSRange(location: NSMaxRange(content), length: NSMaxRange(phrase) - NSMaxRange(content))]
    }

    /// The text of `range` without the markers in it, each character of them taken out once: phrases in one markup may hold
    /// another, and share a marker. The characters at `escapedPlaces` get a backslash.
    static func textOf(_ range: NSRange, in text: NSString, without markers: [NSRange], escaping escapedPlaces: [Int] = []) -> String {
        var places = IndexSet()
        for marker in markers { places.insert(integersIn: marker.location..<NSMaxRange(marker)) }
        let changedRanges = places.rangeView.map { run in NSRange(location: run.lowerBound, length: run.count) }
            + escapedPlaces.map { place in NSRange(location: place, length: 0) }
        let output = NSMutableString(string: text.substring(with: range))
        for changed in changedRanges.sorted(by: { firstRange, secondRange in firstRange.location > secondRange.location }) {
            output.replaceCharacters(in: NSRange(location: changed.location - range.location, length: changed.length), with: changed.length == 0 ? "\\" : "")
        }
        return output as String
    }

    /// The selection without the markers right outside it, as a first press leaves it: with a lone asterisk in the text,
    /// `*two* three*`, the scanner reads another phrase than the one made, and a second press did not give the text back. Nil
    /// where one of the two is another phrase's marker, or the selection has markers of its own, as in `**a** and **b**`.
    static func removingMarkersRightOutside(_ marker: String, selection: NSRange, in text: NSString) -> MarkdownTextEdit? {
        guard selection.length > 0, NSMaxRange(selection) <= text.length, let markerUnit = marker.utf16.first else { return nil }
        let markerLength = marker.utf16.count, selectionEnd = NSMaxRange(selection)
        var start = selection.location, end = selectionEnd
        // Selected from the middle of its markers, a phrase is read by its whole runs (`removingRepeatedMarker`).
        guard text.character(at: start) != markerUnit || text.character(at: end - 1) != markerUnit else { return nil }
        while start > 0, text.character(at: start - 1) == markerUnit { start -= 1 }
        while end < text.length, text.character(at: end) == markerUnit { end += 1 }
        // Runs may be longer than the marker where one stands alone beside it; two asterisks are no italic.
        let shorterRun = min(selection.location - start, end - selectionEnd)
        guard shorterRun >= markerLength, markerLength > 1 || shorterRun != 2 else { return nil }
        guard canBePhraseContent(selection, in: text), !isEscaped(start, in: text) else { return nil }
        let outer = NSRange(location: selection.location - markerLength, length: selection.length + 2 * markerLength)
        guard !isWholePhrase(marker, at: outer, in: text) else {
            return removingPhrase(outer, content: selection, marker: marker, selection: selection, in: text)
        }
        let content = text.substring(with: selection)
        guard markerLength == 1 || !holdsMarker(marker, in: content) else { return nil }
        let isAnotherPhrasesMarker = markedPhrases(marker, in: text, range: text.lineRange(for: selection)).contains { phrase in
            NSMaxRange(phrase.range) == selection.location || phrase.range.location == selectionEnd
        } || markerLength == 1 && markedPhrases(marker + marker, in: text, range: text.lineRange(for: selection)).contains { phrase in
            // In `**one *two* three**` the asterisks after "two* three" are the bold phrase's.
            phrase.contentRange.location == selection.location || NSMaxRange(phrase.contentRange) == selectionEnd
        }
        guard !isAnotherPhrasesMarker else { return nil }
        return MarkdownTextEdit(range: outer, replacement: content, selectionAfter: NSRange(location: outer.location, length: selection.length))
    }

    /// Takes off markers that are no run of one character, such as `<u>` and `</u>`, right outside `range` or at its ends.
    static func removingMarkersThatDiffer(_ marker: String, _ closing: String, around range: NSRange, selection: NSRange,
                                          in text: NSString) -> MarkdownTextEdit? {
        let openingLength = marker.utf16.count, closingLength = closing.utf16.count
        let selectedText = text.substring(with: range)
        if range.location >= openingLength, NSMaxRange(range) + closingLength <= text.length,
           text.substring(with: NSRange(location: range.location - openingLength, length: openingLength)) == marker,
           text.substring(with: NSRange(location: NSMaxRange(range), length: closingLength)) == closing {
            let outer = NSRange(location: range.location - openingLength, length: range.length + openingLength + closingLength)
            return MarkdownTextEdit(range: outer, replacement: selectedText,
                                    selectionAfter: NSRange(location: selection.location - openingLength, length: selection.length))
        }
        guard selectedText.hasPrefix(marker), selectedText.hasSuffix(closing), selectedText.utf16.count >= openingLength + closingLength else { return nil }
        let inner = String(decoding: Array(selectedText.utf16)[openingLength..<(selectedText.utf16.count - closingLength)], as: UTF16.self)
        return MarkdownTextEdit(range: range, replacement: inner, selectionAfter: NSRange(location: range.location, length: inner.utf16.count))
    }

    /// Whether a phrase in that markup ends at `location`.
    static func endsPhrase(_ marker: String, at location: Int, in text: NSString) -> Bool {
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        return markedPhrases(marker, in: text, range: line).contains { phrase in NSMaxRange(phrase.range) == location }
    }

    /// Whether the text at `range`, from its first marker to its last, is one phrase in that markup.
    static func isWholePhrase(_ marker: String, at range: NSRange, in text: NSString) -> Bool {
        markedPhrases(marker, in: text, range: text.lineRange(for: range)).contains { phrase in phrase.hasTheMarker && phrase.range == range }
    }

    /// The markers of the phrases that lie whole in `range`, but for those in the text of a link: they join a phrase made
    /// around them. A marker that stands alone is text, and none of these.
    static func markersOfPhrases(_ marker: String, in range: NSRange, of text: NSString) -> [NSRange] {
        guard text.substring(with: range).contains(marker) else { return [] }
        let links = linkRanges(in: text, range: range)
        let joinedPhrases = markedPhrases(marker, in: text, range: text.lineRange(for: range)).filter { phrase in
            phrase.hasTheMarker && NSIntersectionRange(phrase.range, range) == phrase.range && !isInside(phrase.range, anyOf: links)
        }
        return joinedPhrases.flatMap { phrase in markerRanges(of: phrase.range, content: phrase.contentRange) }
    }

    /// The links and embeds that lie whole in `range`: their text has its own markup, which a phrase around the link leaves.
    static func linkRanges(in text: NSString, range: NSRange) -> [NSRange] {
        MarkdownStyleScanner.spans(in: text, range: text.lineRange(for: range)).compactMap { span in
            guard span.style == .link || span.style == .embed, let whole = span.inlineElementRange,
                  NSIntersectionRange(whole, range) == whole else { return nil }
            return whole
        }
    }

    /// Whether `phrase` is a part of one of the ranges, and not all of it.
    static func isInside(_ phrase: NSRange, anyOf ranges: [NSRange]) -> Bool {
        ranges.contains { range in range.length > phrase.length && NSIntersectionRange(range, phrase) == phrase }
    }

    /// Whether `marker` stands anywhere in `text` but in code and formulas, where `2**3` and `a == b` are what they say, and
    /// in links, whose text has its own markup; a marker after a backslash is text as well.
    static func holdsMarker(_ marker: String, in text: String) -> Bool {
        guard text.contains(marker) else { return false }
        let source = text as NSString, wholeText = NSRange(location: 0, length: source.length)
        let textRanges = MarkdownStyleScanner.spans(in: source, range: wholeText).compactMap { span in
            span.style == .inlineCode || span.style == .math ? span.inlineElementRange ?? span.range : nil
        } + linkRanges(in: source, range: wholeText)
        var searchRange = wholeText
        while true {
            let found = source.range(of: marker, options: .literal, range: searchRange)
            guard found.location != NSNotFound else { return false }
            let isText = textRanges.contains { range in NSIntersectionRange(range, found).length > 0 }
            if !isText, !isEscaped(found.location, in: source) { return true }
            searchRange = NSRange(location: NSMaxRange(found), length: source.length - NSMaxRange(found))
        }
    }

    /// Whether an odd number of backslashes stands right before `location`.
    static func isEscaped(_ location: Int, in text: NSString) -> Bool {
        var start = location
        while start > 0, text.character(at: start - 1) == unichar(UInt8(ascii: "\\")) { start -= 1 }
        return !(location - start).isMultiple(of: 2)
    }

    /// A phrase in one markup: with its markers, without them, and whether they are the marker asked for: a longer run is
    /// another marker, but for bold and italic, whose three asterisks are the two together.
    private typealias MarkedPhrase = (range: NSRange, contentRange: NSRange, hasTheMarker: Bool)

    private static func markedPhrases(_ marker: String, in text: NSString, range: NSRange) -> [MarkedPhrase] {
        if marker == "==" {
            return HighlightColorEditing.highlights(in: text, range: range).map { highlight in (highlight.range, highlight.contentRange, true) }
        }
        if marker == "%%" {
            // Read in the whole note, since a comment may begin lines above.
            return ObsidianComments.commentRanges(inNoteText: text as String).filter { comment in NSIntersectionRange(comment, range).length > 0 }
                .map { comment in (comment, NSRange(location: comment.location + 2, length: comment.length - 4), true) }
        }
        // A formula and text beside it are no formula together.
        guard let style = delimitedStyle(of: marker), style != .math else { return [] }
        let markerLength = marker.utf16.count
        return MarkdownStyleScanner.spans(in: text, range: range).compactMap { span in
            guard span.style == style, let phrase = span.inlineElementRange, phrase.length > 2 * markerLength else { return nil }
            let content = NSRange(location: phrase.location + markerLength, length: phrase.length - 2 * markerLength)
            let written = text.substring(with: phrase), writtenContent = text.substring(with: content)
            let isOneRun = writtenContent.first != marker.first && writtenContent.last != marker.first
            let hasTheMarker = written.hasPrefix(marker) && written.hasSuffix(marker) && (isOneRun || style == .strong || style == .emphasis)
            return (phrase, content, hasTheMarker)
        }
    }
}
