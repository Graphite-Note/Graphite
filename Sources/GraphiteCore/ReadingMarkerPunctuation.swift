/**
 * File: ReadingMarkerPunctuation.swift
 * ------------------------------------
 * Layer: Core
 * Description: Frames the reading view's inline markers with punctuation while the Markdown is parsed, so bold
 *              and italic beside them open and close as beside the Obsidian syntax they stand for.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation

/// The reading view writes a color's `~={…}` and `=~`, a highlight's `==`, `<u>`, `<mark>` and
/// `<br>` as `ReadingMarkers`, private-use characters, which CommonMark reads as letters. A `**`
/// between such a marker and punctuation, as in `~={orange}**If $x$**=~` where the formula's
/// `$` is punctuation, then cannot close (or open) bold, and the reading view showed the
/// asterisks. Obsidian's own delimiters are punctuation, so there the `**` is bold.
///
/// `framing(_:)` puts `frame`, a punctuation character, on each side of every such marker
/// before the Markdown is parsed, and `removingFrames(from:)` takes those frames out of the
/// parsed text before the markers are read.
package enum ReadingMarkerPunctuation {
    /// U+2E31 WORD SEPARATOR MIDDLE DOT: punctuation (Po) to CommonMark, and rare in notes.
    /// A note's own one is never next to a marker, since a frame always is.
    package static let frame: Unicode.Scalar = "\u{2E31}"

    /// The markers that stand inside a line for Obsidian syntax made of punctuation.
    static let inlineMarkers: Set<Unicode.Scalar> = Set([
        ReadingMarkers.colorStartMarker, ReadingMarkers.colorHexEndMarker, ReadingMarkers.colorEndMarker,
        ReadingMarkers.highlightStartMarker, ReadingMarkers.highlightEndMarker,
        ReadingMarkers.coloredHighlightStartMarker, ReadingMarkers.coloredHighlightEndMarker,
        ReadingMarkers.underlineStartMarker, ReadingMarkers.underlineEndMarker, ReadingMarkers.lineBreakMarker,
        ReadingMarkers.backgroundStartMarker, ReadingMarkers.backgroundEndMarker,
        ReadingMarkers.fontScaleStartMarker, ReadingMarkers.fontScaleEndMarker, ReadingMarkers.emphasisJoinMarker,
    ].compactMap { marker in marker.unicodeScalars.first })

    /// Whether `scalar` is one of `inlineMarkers`. Every character of a note is asked, and all but the private-use ones are
    /// ruled out without a look in the set.
    static func isInlineMarker(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0xE000 && inlineMarkers.contains(scalar)
    }

    /// `markdown` with `frame` before and after each inline marker, and what only the parser takes for markup kept text: a
    /// `^` before a link and a `~` that stands alone.
    package static func framing(_ writtenMarkdown: String) -> String {
        let markdown = ReadingEmphasisDelimiters.escapingSingleTildes(in: keepingCaretsBeforeLinks(in: writtenMarkdown))
        guard markdown.unicodeScalars.contains(where: isInlineMarker) else { return markdown }
        var framed = String.UnicodeScalarView()
        for scalar in markdown.unicodeScalars {
            if isInlineMarker(scalar) {
                framed.append(frame)
                framed.append(scalar)
                framed.append(frame)
            } else {
                framed.append(scalar)
            }
        }
        return String(framed)
    }

    /// `markdown` with every `^` before a `[` kept apart from it. Foundation reads `^[text](…)` as text with attributes of
    /// its own and gives nothing at all for a whole text whose attributes it cannot read, which an address is not. An
    /// inline footnote is no longer in the text here, so what is left is a caret before a link, as in `[a]^[b](address)`.
    private static func keepingCaretsBeforeLinks(in markdown: String) -> String {
        guard ASCIIMarkerSearch.contains("^[", inLine: markdown), ASCIIMarkerSearch.contains("](", inLine: markdown) else { return markdown }
        return markdown.replacingOccurrences(of: "^[", with: "^" + String(ReadingMarkers.emphasisJoinMarker) + "[")
    }

    private static let emphasisJoin: Unicode.Scalar = "\u{E011}"

    /// Removes the frames `framing(_:)` put beside the markers of `text`, the text parsed
    /// from framed Markdown, and the emphasis joins, which mean nothing once parsed; a note's own `frame` characters stay.
    package static func removingFrames(from text: inout AttributedString) {
        let scalars = Array(text.unicodeScalars)
        guard scalars.contains(frame) || scalars.contains(emphasisJoin) else { return }
        var frameOffsets: [Int] = []
        for (offset, scalar) in scalars.enumerated() {
            if scalar == emphasisJoin {
                frameOffsets.append(offset)
                continue
            }
            guard scalar == frame else { continue }
            let followsMarker = offset > 0 && inlineMarkers.contains(scalars[offset - 1])
            let precedesMarker = offset + 1 < scalars.count && inlineMarkers.contains(scalars[offset + 1])
            if followsMarker || precedesMarker { frameOffsets.append(offset) }
        }
        // Last first, each index taken from the start, as `ObsidianMarkdownParser` removes markers.
        for offset in frameOffsets.reversed() {
            let frameIndex = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: offset)
            text.removeSubrange(frameIndex..<text.unicodeScalars.index(after: frameIndex))
        }
    }
}
