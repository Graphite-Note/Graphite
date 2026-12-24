/**
 * File: TextColorEditing.swift
 * ----------------------------
 * Layer: Core
 * Description: Colouring a note's text in a palette colour from the iPhone's Aa panel: the selection or the word at
 *              the cursor wrapped in Obsidian's Colors syntax, a coloured section given another colour, the colour
 *              found around the cursor (from its lines alone for a menu), and the colour taken away.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import Foundation

/// Text colour as the Aa panel writes it: `~={#e93147}text=~`, the Colors plugin's syntax the editor's Color menu
/// writes too, and Notion's colour spans (`HTMLColorSpans`) recoloured and removed where a note already has them.
public enum TextColorEditing {
    /// The edit that colours the selection, or the word at the cursor, in `hex`. A selection inside text already
    /// coloured gives that colour's marker or span the new colour instead of nesting another. With no word at the
    /// cursor, an empty coloured section is written with the cursor inside it, ready for typing; with a `placeholder` that
    /// word stands in it, selected, so typing takes its place.
    public static func coloring(in text: NSString, selection unclampedSelection: NSRange, hex: String,
                                paletteHexByName: [String: String] = [:], placeholder: String = "") -> MarkdownTextEdit? {
        guard let canonicalHex = TextColorMarkup.canonicalHex(hex) else { return nil }
        // In a colour's own marks, as in the name `~={red}` has, the coloured text is meant.
        let selection = MarkdownEditing.selectionInsideColorMarkers("~={", in: text, selection: clamped(unclampedSelection, in: text))
        if let section = innermostSection(around: selection, in: text, paletteHexByName: paletteHexByName) {
            let opening = "~={\(canonicalHex)}"
            let shift = opening.utf16.count - section.openingMarkerRange.length
            return MarkdownTextEdit(range: section.openingMarkerRange, replacement: opening,
                                    selectionAfter: NSRange(location: selection.location + shift, length: selection.length))
        }
        if let recolored = HTMLColorSpans.recoloring(in: text, selection: selection, hex: canonicalHex) { return recolored }
        let opening = "~={\(canonicalHex)}"
        if let phrases = MarkdownEditing.phrases(ofLinesIn: selection, in: text) {
            // A colour ends with its paragraph or list item, and before a list, quote or heading marker it would hide the
            // marker, so each line's text gets its own; a line coloured whole gets the new colour.
            let sections = TextColorMarkup.sections(in: text, paletteHexByName: paletteHexByName)
            let wholePhrases = phrases.map { phrase in
                let (line, phraseInLine) = MarkdownEditing.lineAlone(of: phrase, in: text)
                return MarkdownEditing.moved(MarkdownEditing.selectionTakingCutElements("~={", in: line, selection: phraseInLine),
                                             by: phrase.location - phraseInLine.location)
            }.filter { phrase in phrase.length > 0 }
            return MarkdownEditing.edit(rewriting: wholePhrases, in: text, selection: selection) { phrase in
                let whole = sections.first { section in
                    section.openingMarkerRange.location == phrase.location && section.closingMarkerRange.map(NSMaxRange) == NSMaxRange(phrase)
                }
                return opening + text.substring(with: whole?.contentRange ?? phrase) + "=~"
            }
        }
        // A link, code or a phrase the selection cuts is coloured whole: a mark inside its brackets would take it apart.
        let coloredRange = MarkdownEditing.selectionTakingCutElements(
            "~={", in: text, selection: selection.length > 0 ? selection : (MarkdownEditing.wordRange(at: selection.location, in: text) ?? selection))
        guard coloredRange.length > 0 else {
            return MarkdownTextEdit(range: coloredRange, replacement: opening + placeholder + "=~",
                                    selectionAfter: NSRange(location: coloredRange.location + opening.utf16.count, length: placeholder.utf16.count))
        }
        let replacement = opening + text.substring(with: coloredRange) + "=~"
        let textAfterwards = selection.length > 0 ? coloredRange : selection
        return MarkdownTextEdit(range: coloredRange, replacement: replacement,
                                selectionAfter: NSRange(location: textAfterwards.location + opening.utf16.count, length: textAfterwards.length))
    }

    /// The edit that takes the colour away from the selection or the cursor: the Colors syntax's markers first, else a
    /// colour span's. Nil when the text there has no colour.
    public static func removing(in text: NSString, selection: NSRange, paletteHexByName: [String: String] = [:]) -> MarkdownTextEdit? {
        TextColorMarkup.removingColor(in: text, selection: selection, paletteHexByName: paletteHexByName)
            ?? HTMLColorSpans.removingColor(in: text, selection: clamped(selection, in: text))
    }

    /// The colour of the text the selection is in, read from the selection's lines alone, so a long note is not read
    /// whole when a menu opens.
    public static func colorHex(ofLinesAround selection: NSRange, in text: NSString, paletteHexByName: [String: String] = [:]) -> String? {
        guard NSMaxRange(selection) <= text.length else { return nil }
        let linesRange = text.paragraphRange(for: selection)
        let selectionInLines = NSRange(location: selection.location - linesRange.location, length: selection.length)
        return colorHex(around: selectionInLines, in: text.substring(with: linesRange) as NSString, paletteHexByName: paletteHexByName)
    }

    /// The colour of the text the whole selection, or the cursor, is in: the innermost Colors section's, else the
    /// innermost span's that colours its text. Nil for uncoloured text. Reads `text` alone, so callers pass the line.
    public static func colorHex(around unclampedSelection: NSRange, in text: NSString, paletteHexByName: [String: String] = [:]) -> String? {
        let selection = clamped(unclampedSelection, in: text)
        if text.range(of: "~={").location != NSNotFound,
           let section = innermostSection(around: selection, in: text, paletteHexByName: paletteHexByName) {
            return section.hexColor
        }
        guard ASCIIMarkerSearch.mayContainAnyCaseInsensitively(HTMLColorSpans.tagStarts, in: text) else { return nil }
        return HTMLColorSpans.spans(in: text).filter { span in span.textHex != nil && contains(span.contentRange, selection) }
            .max { firstSpan, secondSpan in firstSpan.depth < secondSpan.depth }?.textHex
    }

    private static func innermostSection(around selection: NSRange, in text: NSString, paletteHexByName: [String: String]) -> TextColorSection? {
        TextColorMarkup.sections(in: text, paletteHexByName: paletteHexByName).filter { section in contains(section.contentRange, selection) }
            .max { firstSection, secondSection in firstSection.depth < secondSection.depth }
    }

    /// Whether `selection` lies within `content`, a cursor at either end of it included.
    private static func contains(_ content: NSRange, _ selection: NSRange) -> Bool {
        content.location <= selection.location && NSMaxRange(selection) <= NSMaxRange(content)
    }

    private static func clamped(_ selection: NSRange, in text: NSString) -> NSRange {
        let location = min(max(selection.location, 0), text.length)
        return NSRange(location: location, length: min(max(selection.length, 0), text.length - location))
    }
}
