/**
 * File: MarkdownTextStyler+Colors.swift
 * -------------------------------------
 * Layer: UI
 * Description: Colored text in the editor: the Colors syntax and the HTML tags that color or size their text, and which text an
 *              edit gives or takes a color.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 26/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension MarkdownTextStyler {
    /// A colored section where it is in the note, with the color its text takes.
    struct ColoredSection {
        let openingMarkerRange: NSRange
        let closingMarkerRange: NSRange?
        let contentRange: NSRange
        /// The text's colour; nil for a span that colours only its background.
        let color: PlatformColor?
        /// A span's background colour.
        var background: PlatformColor?
        /// The factor HTML scales the text's font by, with the factors of the sections it is in (`InlineHTMLStyleTags`).
        var fontScale: Double?
        /// The colours as the note has them: a colour made again from the same hex is another object.
        var hexColors: [String?] = []

        var markerRanges: [NSRange] { [openingMarkerRange, closingMarkerRange].compactMap { markerRange in markerRange } }

        /// The section with its markers: an inline element, whose markers show while the
        /// selection touches it.
        var elementRange: NSRange {
            NSRange(location: openingMarkerRange.location, length: NSMaxRange(closingMarkerRange ?? contentRange) - openingMarkerRange.location)
        }
    }

    /// The colored sections of the text between the blank lines around `range`, and where that text is. They are outermost
    /// first, so a deeper section's color wins where they overlap. The range is empty when nothing there can color.
    func coloredParagraphs(around range: NSRange, source: NSString, textStorage: NSTextStorage,
                                   blockContextCheckpoints: MarkdownBlockContextCheckpoints?) -> (sections: [ColoredSection], range: NSRange) {
        let none = (sections: [ColoredSection](), range: NSRange(location: range.location, length: 0))
        if let blockContextCheckpoints, !blockContextCheckpoints.mayContainColorMarker(in: textStorage, source: source) { return none }
        // A color cannot cross a blank line, so the colors touching `range` open and close
        // between the blank lines around it.
        let runStart = Self.paragraphRunStart(atLineContaining: range.location, in: source)
        let runEnd = Self.paragraphRunEnd(atLineContaining: NSMaxRange(range), in: source)
        // Without an opening marker or a span there is nothing to color: the common case, answered without parsing.
        let runRange = NSRange(location: runStart, length: runEnd - runStart)
        let hasColorsMarker = configuration.colorsEnabled && source.range(of: "~={", range: runRange).location != NSNotFound
        let hasSpan = HTMLColorSpans.tagStarts.contains { tagStart in
            source.range(of: tagStart, options: .caseInsensitive, range: runRange).location != NSNotFound
        }
        // Tags that size text are drawn in Live Preview only: source mode shows its HTML as written.
        let hasStyleTag = configuration.mode == .livePreview && InlineHTMLStyleTags.tagStarts.contains { tagStart in
            source.range(of: tagStart, options: .caseInsensitive, range: runRange).location != NSNotFound
        }
        guard hasColorsMarker || hasSpan || hasStyleTag else { return none }
        let contextStart = colorContextStart(of: runRange, source: source, textStorage: textStorage, blockContextCheckpoints: blockContextCheckpoints)
        let contextText = source.substring(with: NSRange(location: contextStart, length: runEnd - contextStart)) as NSString
        let colorsSections = hasColorsMarker ? TextColorMarkup.sections(in: contextText, paletteHexByName: configuration.paletteHexByName)
            .sorted { firstSection, secondSection in firstSection.depth < secondSection.depth }.compactMap { section -> ColoredSection? in
                guard let color = PlatformColor.legibleNoteText(hex: section.hexColor) else { return nil }
                return ColoredSection(openingMarkerRange: section.openingMarkerRange.shifted(by: contextStart),
                                      closingMarkerRange: section.closingMarkerRange?.shifted(by: contextStart),
                                      contentRange: section.contentRange.shifted(by: contextStart), color: color, hexColors: [section.hexColor])
            } : []
        let colorSpans = hasSpan ? HTMLColorSpans.spans(in: contextText).sorted { first, second in first.depth < second.depth } : []
        let styleTags = hasStyleTag ? InlineHTMLStyleTags.found(in: contextText) : nil
        // A colour span's size (`<span style="color:…; font-size:…">`) is its pair's in `styleTags`.
        let spanFontScales = Dictionary(styleTags?.elements.map { element in (element.openingTagRange.location, element.fontScale) } ?? [],
                                        uniquingKeysWith: { first, _ in first })
        let spanSections = colorSpans.map { span in
            ColoredSection(openingMarkerRange: span.openingTagRange.shifted(by: contextStart), closingMarkerRange: span.closingTagRange.shifted(by: contextStart),
                           contentRange: span.contentRange.shifted(by: contextStart), color: span.textHex.flatMap(PlatformColor.legibleNoteText(hex:)),
                           background: span.backgroundHex.flatMap(PlatformColor.noteBackground(hex:)),
                           fontScale: spanFontScales[span.openingTagRange.location] ?? nil, hexColors: [span.textHex, span.backgroundHex])
        }
        let colorSpanOpenings = Set(colorSpans.map(\.openingTagRange.location))
        let styleSections = styleTags.map { tags in Self.sections(of: tags, besides: colorSpanOpenings, shiftedBy: contextStart) } ?? []
        return (Self.nestingFontScales(of: colorsSections + spanSections + styleSections), runRange)
    }

    static func sections(_ sections: [ColoredSection], touching range: NSRange) -> [ColoredSection] {
        sections.filter { section in NSIntersectionRange(section.elementRange, range).length > 0 }
    }

    /// The sections of HTML tags that size or colour text, other than the colour spans that open
    /// at `colorSpanOpenings`, and of wrapper tags alone on their lines, whose only look is that
    /// they are hidden while the cursor is away, as Obsidian draws such a tag as an empty block.
    private static func sections(of styleTags: InlineHTMLStyleTags, besides colorSpanOpenings: Set<Int>, shiftedBy offset: Int) -> [ColoredSection] {
        let elementSections = styleTags.elements.filter { element in !colorSpanOpenings.contains(element.openingTagRange.location) }.map { element in
            ColoredSection(openingMarkerRange: element.openingTagRange.shifted(by: offset), closingMarkerRange: element.closingTagRange.shifted(by: offset),
                           contentRange: element.contentRange.shifted(by: offset), color: element.colorHex.flatMap(PlatformColor.legibleNoteText(hex:)),
                           fontScale: element.fontScale, hexColors: [element.colorHex])
        }
        let wrapperSections = styleTags.wrapperTagRanges.map { tagRange in
            ColoredSection(openingMarkerRange: tagRange.shifted(by: offset), closingMarkerRange: nil,
                           contentRange: NSRange(location: NSMaxRange(tagRange) + offset, length: 0), color: nil)
        }
        return elementSections + wrapperSections
    }

    /// `sections` with each font scale multiplied by those of the sections it is inside, as a
    /// browser draws `<small>` inside `<small>`, so a scale is applied once to the unscaled font.
    private static func nestingFontScales(of sections: [ColoredSection]) -> [ColoredSection] {
        let scaled = sections.enumerated().filter { _, section in section.fontScale != nil }
        guard scaled.count > 1 else { return sections }
        var nested = sections
        // Tags are closed in the order they opened, so the sections around one are those opened before it and not over yet.
        var openSections: [(end: Int, fontScale: Double)] = []
        for (index, section) in scaled.sorted(by: { first, second in first.element.elementRange.location < second.element.elementRange.location }) {
            while let openSection = openSections.last, openSection.end < NSMaxRange(section.elementRange) { openSections.removeLast() }
            let fontScale = (section.fontScale ?? 1) * (openSections.last?.fontScale ?? 1)
            nested[index].fontScale = fontScale
            openSections.append((NSMaxRange(section.contentRange), fontScale))
        }
        return nested
    }

    /// The colored sections a character was styled in, outermost first, as `look(ofSections:)` names them. A color can go on for
    /// lines; the text beside restyled lines says by it whether an edit in them changed its color too.
    private static let coloredSectionsKey = NSAttributedString.Key("GraphiteColoredSections")

    /// What the sections a character is in make of it; nil for one in none.
    private static func look(ofSections sections: [ColoredSection]) -> String? {
        guard !sections.isEmpty else { return nil }
        return sections.map { section in
            section.hexColors.map { hexColor in hexColor ?? "-" }.joined(separator: " ") + " " + (section.fontScale.map { scale in String(scale) } ?? "-")
        }.joined(separator: ", ")
    }

    /// `styledRange`, larger where its edit changed what lies beside it: a tag broken or a marker deleted there left the
    /// lines further down in their color, and markers on other lines hidden, until the note was opened again.
    func rangeWhereColorsChange(around styledRange: NSRange, paragraphs: (sections: [ColoredSection], range: NSRange), in textStorage: NSTextStorage,
                                        revealedMarkup: RevealedMarkup?) -> NSRange {
        let documentRange = NSRange(location: 0, length: textStorage.length)
        let sections = Self.sections(paragraphs.sections, touching: styledRange)
        var changedRange = Self.rangeLookingOtherwise(than: paragraphs.sections, in: paragraphs.range, of: textStorage, beyond: styledRange)
        for neighbor in [styledRange.location - 1, NSMaxRange(styledRange)] where NSLocationInRange(neighbor, documentRange) {
            let sectionsNow = sections.filter { section in NSLocationInRange(neighbor, section.elementRange) }
            let previousLook = textStorage.attribute(Self.coloredSectionsKey, at: neighbor, effectiveRange: nil) as? String
            guard previousLook != Self.look(ofSections: sectionsNow) else { continue }
            if previousLook != nil {
                // Asked for only here: around text without a color it is most of the note.
                var styledTogether = NSRange()
                _ = textStorage.attribute(Self.coloredSectionsKey, at: neighbor, longestEffectiveRange: &styledTogether, in: documentRange)
                changedRange = NSUnionRange(changedRange, styledTogether)
            }
            changedRange = sectionsNow.reduce(changedRange) { unionRange, section in NSUnionRange(unionRange, section.elementRange) }
        }
        for section in sections {
            let showsMarkers = showsInlineElement(at: section.elementRange, revealedMarkup: revealedMarkup)
            for markerRange in section.markerRanges where markerRange.length > 0 && NSIntersectionRange(markerRange, changedRange).length == 0 {
                let font = textStorage.attribute(.font, at: markerRange.location, effectiveRange: nil) as? PlatformFont
                if (font?.pointSize == Self.concealedFont.pointSize) == showsMarkers { changedRange = NSUnionRange(changedRange, markerRange) }
            }
        }
        return NSIntersectionRange(changedRange, documentRange)
    }

    /// Colors the sections' text and hides or tints their markers, in the parts of them inside `restyledRanges` (in text
    /// order, not overlapping, already styled otherwise).
    func applyColors(of sections: [ColoredSection], within restyledRanges: [NSRange], to textStorage: NSMutableAttributedString,
                     revealedMarkup: RevealedMarkup?) {
        guard !sections.isEmpty else { return }
        let documentRange = NSRange(location: 0, length: textStorage.length)
        func pieces(of range: NSRange) -> [NSRange] { Self.pieces(of: NSIntersectionRange(range, documentRange), within: restyledRanges) }
        nameSections(sections, in: textStorage, pieces: pieces)
        for section in sections {
            for piece in pieces(of: section.contentRange) {
                if let color = section.color { textStorage.addAttribute(.foregroundColor, value: color, range: piece) }
                if let background = section.background { textStorage.addAttribute(.backgroundColor, value: background, range: piece) }
            }
            let showsMarkers = showsInlineElement(at: section.elementRange, revealedMarkup: revealedMarkup)
            for piece in section.markerRanges.flatMap(pieces) {
                if showsMarkers {
                    textStorage.addAttribute(.foregroundColor, value: (section.color ?? Self.secondaryTextColor).withAlphaComponent(0.55), range: piece)
                } else {
                    conceal(piece, in: textStorage)
                }
            }
        }
        // Outer sections first, so a nested section's scale, which includes theirs, is the one its text keeps.
        let scaledSections = sections.filter { section in section.fontScale != nil }
            .sorted { first, second in first.openingMarkerRange.location < second.openingMarkerRange.location }
        for section in scaledSections {
            for piece in pieces(of: section.contentRange) { scaleFonts(in: piece, by: section.fontScale ?? 1, in: textStorage) }
        }
    }

    /// Leaves on the text which sections it is in (`coloredSectionsKey`).
    private func nameSections(_ sections: [ColoredSection], in textStorage: NSMutableAttributedString, pieces: (NSRange) -> [NSRange]) {
        for (range, look) in Self.looks(ofSections: sections) {
            for piece in pieces(range) { textStorage.addAttribute(Self.coloredSectionsKey, value: look, range: piece) }
        }
    }

    /// The parts of the text the sections cover, in order, each with its look.
    private static func looks(ofSections sections: [ColoredSection]) -> [(range: NSRange, look: String)] {
        let bounds = Set(sections.flatMap { section in [section.elementRange.location, NSMaxRange(section.elementRange)] }).sorted()
        var indicesToOpen = sections.indices.sorted { first, second in sections[first].elementRange.location < sections[second].elementRange.location }[...]
        var openIndices: [Int] = []
        var looks: [(range: NSRange, look: String)] = []
        for (start, end) in zip(bounds, bounds.dropFirst()) {
            openIndices.removeAll { index in NSMaxRange(sections[index].elementRange) <= start }
            while let index = indicesToOpen.first, sections[index].elementRange.location <= start { openIndices.append(indicesToOpen.removeFirst()) }
            openIndices.sort()
            guard let look = look(ofSections: openIndices.map { index in sections[index] }) else { continue }
            looks.append((NSRange(location: start, length: end - start), look))
        }
        return looks
    }

    /// `styledRange`, with the text of `range` that was styled in other sections than `sections` has there: a comment opened in
    /// a paragraph takes the tags of the lines further down their color and size.
    private static func rangeLookingOtherwise(than sections: [ColoredSection], in range: NSRange, of textStorage: NSTextStorage, beyond styledRange: NSRange) -> NSRange {
        var changedRange = styledRange
        var looks = Self.looks(ofSections: sections)[...]
        var location = range.location
        let end = min(NSMaxRange(range), textStorage.length)
        while location < end {
            if NSLocationInRange(location, styledRange) {
                location = NSMaxRange(styledRange)
                continue
            }
            while let first = looks.first, NSMaxRange(first.range) <= location { looks.removeFirst() }
            var styledTogether = NSRange()
            let styledLook = textStorage.attribute(coloredSectionsKey, at: location, longestEffectiveRange: &styledTogether,
                                                   in: NSRange(location: location, length: end - location)) as? String
            let isInSections = looks.first.map { first in first.range.location <= location } ?? false
            let look = isInSections ? looks.first?.look : nil
            let lookEnd = looks.first.map { first in isInSections ? NSMaxRange(first.range) : first.range.location } ?? end
            let pieceEnd = min(NSMaxRange(styledTogether), lookEnd, end)
            if styledLook != look { changedRange = NSUnionRange(changedRange, NSRange(location: location, length: pieceEnd - location)) }
            location = pieceEnd
        }
        return changedRange
    }

    /// The font a run had before HTML scaled it, kept on the run so that scaling it again, as a
    /// section inside another scales it once more, starts from it and not from the
    /// scaled font. Restyling a range sets its attributes anew and drops it.
    static let unscaledFontKey = NSAttributedString.Key("GraphiteUnscaledFont")

    /// Scales the fonts of `range` by `scale` from their unscaled sizes; hidden markup, drawn
    /// formulas and pictures keep theirs.
    private func scaleFonts(in range: NSRange, by scale: Double, in textStorage: NSMutableAttributedString) {
        textStorage.enumerateAttributes(in: range) { attributes, runRange, _ in
            guard let font = attributes[.font] as? PlatformFont, font.pointSize > Self.concealedFont.pointSize,
                  attributes[ConcealedReplacement.mathAttributeKey] == nil, attributes[ConcealedReplacement.pictureAttributeKey] == nil else { return }
            let unscaledFont = attributes[Self.unscaledFontKey] as? PlatformFont ?? font
            textStorage.addAttribute(.font, value: Self.font(unscaledFont, scaledBy: scale), range: runRange)
            textStorage.addAttribute(Self.unscaledFontKey, value: unscaledFont, range: runRange)
        }
    }

    private static func font(_ font: PlatformFont, scaledBy scale: Double) -> PlatformFont {
        let size = font.pointSize * CGFloat(scale)
        #if canImport(UIKit)
        return UIFont(descriptor: font.fontDescriptor, size: size)
        #else
        return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
        #endif
    }

    /// Blank lines tried, going back, for one outside fenced code and `$$` math before the
    /// colors are parsed from the top of the note instead.
    private static let maximumColorContextProbes = 8

    /// Where color parsing starts: a blank-line boundary outside fenced code and `$$` math.
    /// `TextColorMarkup` finds code and math blocks only from their opening lines, so a
    /// context starting at a blank line inside a code block would read its closing fence as
    /// an opening one, coloring the code and treating the prose after it as code. The code of a list item is read from the
    /// item on: without it, a fence indented for the item is text.
    private func colorContextStart(of runRange: NSRange, source: NSString, textStorage: NSTextStorage,
                                   blockContextCheckpoints: MarkdownBlockContextCheckpoints?) -> Int {
        var contextStart = runRange.location
        let holdsFence = ["```", "~~~"].contains { fence in source.range(of: fence, options: .literal, range: runRange).location != NSNotFound }
        for _ in 0..<Self.maximumColorContextProbes {
            guard contextStart > 0 else { return 0 }
            let blockContext = blockContextCheckpoints?.blockContext(atLineStart: contextStart, in: textStorage, source: source)
                ?? MarkdownStyleScanner.blockContext(atLineContaining: contextStart, in: source)
            let mayHoldCodeOfItemAbove = (holdsFence || contextStart < runRange.location) && [0x20, 0x09].contains(source.character(at: contextStart))
            if blockContext == .normal, !mayHoldCodeOfItemAbove { return contextStart }
            contextStart = Self.paragraphRunStart(atLineContaining: contextStart - 1, in: source)
        }
        return 0
    }
}
