/**
 * File: NotePDFTextScan.swift
 * ---------------------------
 * Layer: UI
 * Description: What a printed block's Markdown holds besides its words: the vault images drawn inside its text,
 *              loaded before the block is drawn, and its web links, which the finished PDF makes clickable; read with
 *              Foundation's Markdown parser off the main thread.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// The inline images and web links of a block's Markdown. The reading view's own parser runs on
/// the main actor; links and images are standard Markdown in the prepared text, which
/// Foundation's parser reads anywhere.
struct NotePDFTextScan: Sendable {
    /// Images in the vault drawn inside the text.
    let inlineImageLocations: [URL]
    let webLinks: [NotePDFWebLink]

    /// The Unicode private use area, where the reading view's markers are.
    private static let privateUseScalars: ClosedRange<UInt32> = 0xE000...0xF8FF
    /// The markers followed by a colour, a font's factor, or what a formula is drawn from, which one of `valueEndScalars` ends
    /// and which is not a word.
    private static let scalarsBeforeValue = Set([ReadingMarkers.colorStartMarker, ReadingMarkers.backgroundStartMarker,
                                                 ReadingMarkers.fontScaleStartMarker, ReadingMarkers.coloredHighlightStartMarker,
                                                 ReadingMarkers.expandedFormulaStartMarker]
        .flatMap { marker in Array(marker.unicodeScalars) })
    private static let valueEndScalars = Set([ReadingMarkers.colorHexEndMarker, ReadingMarkers.expandedFormulaEndMarker]
        .flatMap { marker in Array(marker.unicodeScalars) })
    /// Schemes of links a PDF reader opens; Graphite's own links lead nowhere outside the app.
    private static let webSchemes: Set<String> = ["http", "https", "mailto"]

    /// Full Markdown, keeping going past syntax Foundation does not know (math, Graphite's markers).
    private static let parsingOptions = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: false, interpretedSyntax: .full,
                                                                                failurePolicy: .returnPartiallyParsedIfPossible)

    /// Parses the texts off the main thread.
    static func scanning(_ markdownTexts: [String], root: URL) async -> NotePDFTextScan {
        let candidates = markdownTexts.filter { text in text.contains("](") || text.contains("://") || text.contains("mailto:") }
        guard !candidates.isEmpty else { return NotePDFTextScan(inlineImageLocations: [], webLinks: []) }
        return await Task.detached(priority: .userInitiated) {
            var imageLocations: [URL] = []
            var webLinks: [NotePDFWebLink] = []
            for text in candidates {
                // Text Foundation cannot parse holds no link or image to find.
                let parsed = try? AttributedString(markdown: text, options: parsingOptions, baseURL: root) // Unparsed: no links.
                guard let attributedText = parsed else { continue }
                imageLocations += attributedText.runs.compactMap { run in run.imageURL }.filter { location in isInVault(location, root: root) }
                webLinks += Self.links(in: attributedText)
            }
            return NotePDFTextScan(inlineImageLocations: imageLocations, webLinks: webLinks)
        }.value
    }

    /// Loads the inline images into the reading view's cache, from which its texts draw them
    /// at once (Textual patch 18). An image that cannot be read is left out, as the reading
    /// view leaves it out.
    func loadInlineImages() async {
        for location in inlineImageLocations {
            guard !Task.isCancelled else { return }
            _ = try? await ReadingImageCache.shared.thumbnail(for: URL(fileURLWithPath: location.path), kind: .inline) // An unreadable image is not drawn.
        }
    }

    /// A heading's words without its Markdown, for the PDF's outline.
    static func plainText(of markdown: String, root: URL) async -> String {
        await Task.detached(priority: .userInitiated) {
            // Framed as the reading view frames them, so bold beside a marker loses its `**` here too.
            let framed = ReadingMarkerPunctuation.framing(markdown)
            guard var attributedText = try? AttributedString(markdown: framed, options: parsingOptions, baseURL: root) else { // Unparsed: listed as written.
                return markdown
            }
            ReadingMarkerPunctuation.removingFrames(from: &attributedText)
            return words(of: String(attributedText.characters)).trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    /// Text without Graphite's private-use markers (highlights, colours) and the colours between them, which are not words.
    private static func words(of text: String) -> String {
        var wordScalars = String.UnicodeScalarView()
        var isInValue = false
        for scalar in text.unicodeScalars {
            if scalarsBeforeValue.contains(scalar) {
                isInValue = true
            } else if valueEndScalars.contains(scalar) {
                isInValue = false
            } else if !isInValue, !privateUseScalars.contains(scalar.value) {
                wordScalars.append(scalar)
            }
        }
        return String(wordScalars)
    }

    /// Each web link once per stretch of text it covers, its runs joined, with the letters around it.
    private static func links(in attributedText: AttributedString) -> [NotePDFWebLink] {
        /// The letters and digits of the whole text, as UTF-16 units.
        var letters: [UInt16] = []
        var stretches: [(text: String, destination: URL?, letters: Range<Int>)] = []
        var lastIntent: PresentationIntent?
        for run in attributedText.runs {
            let destination = run.link.flatMap { link in webSchemes.contains(link.scheme?.lowercased() ?? "") ? link : nil }
            let runText = String(attributedText[run.range].characters)
            let start = letters.count
            letters += words(of: runText).utf16.filter(NotePDFLinkMatching.isLetterOrDigit)
            // Two items or cells one after another can link to the same address: each is a link, found by its own words.
            let isInSameParagraph = run.presentationIntent == lastIntent
            lastIntent = run.presentationIntent
            if let last = stretches.last, last.destination == destination, isInSameParagraph {
                stretches[stretches.count - 1] = (last.text + runText, destination, last.letters.lowerBound..<letters.count)
            } else {
                stretches.append((runText, destination, start..<letters.count))
            }
        }
        return stretches.compactMap { stretch in
            guard let destination = stretch.destination, !stretch.text.isEmpty else { return nil }
            return NotePDFWebLink(text: words(of: stretch.text), destination: destination,
                                  lettersBefore: Array(letters[..<stretch.letters.lowerBound].suffix(NotePDFWebLink.neighbourCount)),
                                  lettersAfter: Array(letters[stretch.letters.upperBound...].prefix(NotePDFWebLink.neighbourCount)))
        }
    }

    /// Whether a location is a file inside the vault, as the reading view's image loader requires.
    private static func isInVault(_ location: URL, root: URL) -> Bool {
        let normalizedRoot = root.resolvingSymlinksInPath().path + "/"
        return location.isFileURL && URL(fileURLWithPath: location.path).resolvingSymlinksInPath().path.hasPrefix(normalizedRoot)
    }
}
