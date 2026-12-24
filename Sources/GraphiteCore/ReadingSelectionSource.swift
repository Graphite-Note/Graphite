/**
 * File: ReadingSelectionSource.swift
 * ----------------------------------
 * Layer: Core
 * Description: Where text selected in the reading view is written in the note, so that a highlight, bold or code can be
 *              put around it there.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// Finds the source of text selected in the reading view.
///
/// The reading view shows a block without its markup, and a paragraph of a callout or a list apart from the rest of the
/// block. The characters it shows are therefore looked for among those of the block that its markup leaves to be read,
/// without the spaces between them, and the words around the selection tell two places with the same words apart. An
/// answer that is not certain is none: an edit of the wrong words is worse than no edit.
public enum ReadingSelectionSource {
    /// A shown text as the reading view gives it: what stands before the selection, the selection and what follows it.
    public struct ShownText: Equatable, Sendable {
        public let before: String
        public let selected: String
        public let after: String

        public init(before: String, selected: String, after: String) {
            self.before = before; self.selected = selected; self.after = after
        }
    }

    /// How many shown characters on both sides of a selection must agree with a place for it to be told from the others.
    private static let fewestCharactersTellingPlacesApart = 3
    private static let htmlTag = MarkdownStyleScannerPattern.htmlTag.compiled()

    /// The range of `note` that `shown.selected` is drawn from, within `block`; nil when the block does not hold it, as for
    /// text of an embedded note, or when it cannot be told which of several places it is. Text in a formula or a block of
    /// code is not found either, as markup is no markup there, nor text of several cells of a table, as markup ends with its
    /// cell.
    public static func range(of shown: ShownText, inBlock block: NSRange, of note: NSString) -> NSRange? {
        let selected = readCharacters(of: shown.selected)
        guard !selected.isEmpty else { return nil }
        let written = readCharacters(ofBlock: block, in: note)
        let writtenCharacters = written.map(\.character)
        let places = occurrences(of: selected, in: writtenCharacters)
        guard !places.isEmpty else { return nil }
        let before = readCharacters(of: shown.before), after = readCharacters(of: shown.after)
        let shownPlaces = occurrences(of: selected, in: before + selected + after)
        guard let place = place(among: places, shownPlaces: shownPlaces, before: before, after: after, selectedCount: selected.count,
                                written: writtenCharacters) else { return nil }
        let first = written[place], last = written[place + selected.count - 1]
        let range = takingWholeTags(NSRange(location: first.location, length: last.location + 1 - first.location), in: note)
        return reachesOverCells(range, ofTableIn: block, of: note) ? nil : range
    }

    /// Whether `range` goes from one cell of a table into another: `==Rex | 7==` would show its marks in both.
    private static func reachesOverCells(_ range: NSRange, ofTableIn block: NSRange, of note: NSString) -> Bool {
        let hasBarBetween = (range.location..<NSMaxRange(range)).contains { location in
            note.character(at: location) == MarkdownTableUnit.pipe
                && !(location > 0 && note.character(at: location - 1) == MarkdownTableUnit.backslash)
        }
        guard hasBarBetween else { return false }
        // A table's second line is above each of its rows, and under its first.
        var line = note.lineRange(for: NSRange(location: range.location, length: 0))
        if NSMaxRange(line) < note.length { line = note.lineRange(for: NSRange(location: NSMaxRange(line), length: 0)) }
        while true {
            let content = MarkdownQuoteSyntax.markersAndTrimmedContent(of: note.substring(with: line), maximumDepth: .max).content
            if content.contains("|"), MarkdownTableSyntax.isDelimiterRow(content) { return true }
            guard line.location > block.location else { return false }
            line = note.lineRange(for: NSRange(location: line.location - 1, length: 0))
        }
    }

    /// Markup inside a tag ends the tag there, so a tag of which a part is selected is taken whole.
    private static func takingWholeTags(_ range: NSRange, in note: NSString) -> NSRange {
        MarkdownStyleScanner.spans(in: note, range: range)
            .filter { span in span.style == .tag && NSIntersectionRange(span.range, range).length > 0 }
            .reduce(range) { whole, tag in NSUnionRange(whole, tag.range) }
    }

    /// Which of the places in the note is the one shown: the only one, the one with the same number among as many, or the
    /// one whose surroundings agree with what is shown around the selection for longer than any other's.
    private static func place(among places: [Int], shownPlaces: [Int], before: [unichar], after: [unichar], selectedCount: Int, written: [unichar]) -> Int? {
        if places.count == 1, shownPlaces.count == 1 { return places[0] }
        let agreements = places.map { place in
            agreement(before.reversed(), written[..<place].reversed()) + agreement(after, written[(place + selectedCount)...])
        }
        let mostAgreement = agreements.max() ?? 0
        let bestPlaces = zip(places, agreements).filter { _, agreement in agreement == mostAgreement }
        // All the text shown around the selection agrees, or enough of it to tell the place from the others.
        if bestPlaces.count == 1, mostAgreement >= min(before.count + after.count, fewestCharactersTellingPlacesApart) { return bestPlaces[0].0 }
        if places.count == shownPlaces.count, let number = shownPlaces.firstIndex(of: before.count) { return places[number] }
        return nil
    }

    private static func agreement(_ first: some Sequence<unichar>, _ second: some Sequence<unichar>) -> Int {
        zip(first, second).prefix { firstCharacter, secondCharacter in firstCharacter == secondCharacter }.count
    }

    /// Where `selected` begins in `characters`, each place after the end of the one before.
    private static func occurrences(of selected: [unichar], in characters: [unichar]) -> [Int] {
        guard let firstCharacter = selected.first, characters.count >= selected.count else { return [] }
        var places: [Int] = []
        var index = 0
        while index <= characters.count - selected.count {
            if characters[index] == firstCharacter, characters[index..<(index + selected.count)].elementsEqual(selected) {
                places.append(index)
            }
            index += 1
        }
        return places
    }

    // MARK: What is read

    /// A shown text's characters without its spaces, what stands for a picture or a formula in it, and the characters that
    /// are markup in some places and text in others.
    private static func readCharacters(of shownText: String) -> [unichar] {
        shownText.utf16.filter { character in !isLeftOut(character) }
    }

    /// The characters of a block its markup leaves to be read, with their places in the note.
    private static func readCharacters(ofBlock block: NSRange, in note: NSString) -> [(character: unichar, location: Int)] {
        let block = NSIntersectionRange(block, NSRange(location: 0, length: note.length))
        guard block.length > 0 else { return [] }
        var isMarkup = [Bool](repeating: false, count: block.length)
        func hide(_ range: NSRange) {
            let markup = NSIntersectionRange(range, block)
            for location in markup.location..<NSMaxRange(markup) { isMarkup[location - block.location] = true }
        }
        let spans = MarkdownStyleScanner.spans(in: note, range: block)
        for span in spans where hidesOrGuards(span.style) {
            // An embed's name is not what the embed shows.
            hide(span.style == .embed ? span.inlineElementRange ?? span.range : span.range)
        }
        // Colors, comments and HTML tags, which the editor's scanner leaves as text.
        let blockText = note.substring(with: block)
        let codeRanges = spans.filter { span in span.style == .inlineCode }.map(\.range)
        let colorMarkers = TextColorMarkup.sections(in: blockText as NSString)
            .flatMap { section in [section.openingMarkerRange] + (section.closingMarkerRange.map { closing in [closing] } ?? []) }
        let otherMarkup = colorMarkers
            + ObsidianComments.commentRanges(in: blockText) + htmlTag.matches(in: blockText, range: NSRange(location: 0, length: block.length)).map(\.range)
        for range in otherMarkup {
            let rangeInNote = NSRange(location: block.location + range.location, length: range.length)
            if !codeRanges.contains(where: { code in NSIntersectionRange(code, rangeInNote).length > 0 }) { hide(rangeInNote) }
        }
        return (block.location..<NSMaxRange(block)).compactMap { location in
            guard !isMarkup[location - block.location] else { return nil }
            let character = note.character(at: location)
            return isLeftOut(character) ? nil : (character, location)
        }
    }

    /// Whether a span's characters are markup the reading view hides, or text that markup would change nothing in.
    private static func hidesOrGuards(_ style: MarkdownStyle) -> Bool {
        switch style {
        case .syntaxMarker, .concealableMarker, .listMarker, .taskMarker, .subpathSeparator, .horizontalRule, .frontmatter, .embed, .math, .codeBlock,
             .footnote, .comment: true
        case .heading, .strong, .emphasis, .strikethrough, .highlight, .coloredHighlight, .inlineCode, .link, .tag, .quote, .calloutTitle: false
        }
    }

    /// Spaces, which the two texts have in other numbers, and the backslash and the bar, which are markup of an escaped
    /// character and of a table's cells.
    private static func isLeftOut(_ character: unichar) -> Bool {
        switch character {
        case 0x5C, 0x7C, 0xFFFC, 0x200B, 0xFEFF: return true
        default:
            guard let scalar = UnicodeScalar(character) else { return false } // Half of an emoji.
            return CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
    }
}
