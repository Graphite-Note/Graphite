/**
 * File: PDFCitation.swift
 * -----------------------
 * Layer: Core
 * Description: Links to a page of a PDF or a place on it, and quotes from a PDF, as Obsidian writes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation

/// Links to a PDF page and quotes from a PDF, written as Obsidian writes them: a link shows
/// the file and page (`[[Paper.pdf#page=3|Paper, p.3]]`) and a quote is a Markdown quote
/// followed by that link.
public enum PDFCitation {
    /// The most characters of a passage's text its link shows.
    private static let maximumLabelLength = 80

    /// The link text a note gets for a page of a PDF.
    /// - Parameters:
    ///   - linkTarget: The PDF as the vault's link format names it (see `LinkCompletion.linkTarget`).
    ///   - displayName: The PDF's name without extension, shown in the link.
    ///   - pageNumber: One-based.
    public static func pageLink(linkTarget: String, displayName: String, pageNumber: Int, usesWikilinks: Bool) -> String {
        FileFragmentLink.text(linkTarget: linkTarget, fragment: "page=\(pageNumber)", label: "\(displayName), p.\(pageNumber)", usesWikilinks: usesWikilinks)
    }

    /// The name of a note made for a page of a PDF, as a link to the page reads ("Paper, p.3"): without the characters a
    /// note's name cannot have, and cut where the file system would not store it.
    public static func pageNoteName(displayName: String, pageNumber: Int) -> String {
        let suffix = ", p.\(pageNumber)"
        let replacements: [Character: Character] = ["[": "(", "]": ")", "|": " ", "^": " ", "#": " "]
        var name = String(displayName.map { character in replacements[character] ?? character })
            .split(separator: " ").joined(separator: " ")
        let maximumNameBytes = FileNameRules.maximumFileNameBytes - FileNameRules.reservedSuffixBytes - suffix.utf8.count
        while name.utf8.count > maximumNameBytes { name.removeLast() }
        return (name.isEmpty ? "PDF" : name) + suffix
    }

    /// The link text a note gets for a place on a page, showing the text there, or the file
    /// and page without any (a mark on a scanned page, or the link under a quote).
    public static func placeLink(linkTarget: String, displayName: String, place: PDFLinkPlace, quotedText: String?, usesWikilinks: Bool) -> String {
        let label = quotedText.flatMap(label(quoting:)) ?? "\(displayName), p.\(place.pageNumber)"
        return FileFragmentLink.text(linkTarget: linkTarget, fragment: place.fragment, label: label, usesWikilinks: usesWikilinks)
    }

    /// A passage as a link shows it: one line, cut at a word, without the characters that
    /// end or divide a Wikilink. Nil when nothing readable is left.
    private static func label(quoting text: String) -> String? {
        let replacements: [Character: Character] = ["[": "(", "]": ")", "|": " "]
        let singleLine = readableParagraphs(of: text).joined(separator: " ")
        let words = String(singleLine.map { character in replacements[character] ?? character }).split(separator: " ")
        guard var label = words.first.map(String.init) else { return nil }
        for word in words.dropFirst() {
            guard label.count + 1 + word.count <= maximumLabelLength else { return label + "…" }
            label += " " + word
        }
        return label.count <= maximumLabelLength ? label : label.prefix(maximumLabelLength) + "…"
    }

    /// Selected PDF text as a Markdown quote, followed by the link to its page.
    public static func quote(_ selectedText: String, link: String) -> String {
        let paragraphs = readableParagraphs(of: selectedText)
        let quotedLines = paragraphs.enumerated().flatMap { index, paragraph in
            index == 0 ? ["> " + paragraph] : [">", "> " + paragraph]
        }
        return quotedLines.joined(separator: "\n") + "\n\n" + link
    }

    /// Text selected in a PDF comes with the page's line breaks and hyphenation. Lines are
    /// joined into paragraphs, a word split by a hyphen at a line end is joined again, and
    /// blank lines separate paragraphs.
    static func readableParagraphs(of text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        var paragraphs: [String] = []
        var current = ""
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current); current = "" }
                continue
            }
            if current.isEmpty {
                current = line
            } else if current.hasSuffix("-"), let first = line.first, let beforeHyphen = current.dropLast().last, beforeHyphen.isLetter || beforeHyphen.isNumber {
                // "hyphen-" + "ation" was one word broken at the line's end; "1990-" + "2000"
                // and "Mid-" + "Atlantic" keep their hyphen. A compound such as "well-known"
                // broken at its hyphen cannot be told from hyphenation and loses it.
                current = first.isLowercase && beforeHyphen.isLetter ? String(current.dropLast()) + line : current + line
            } else {
                current += " " + line
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.map { paragraph in
            paragraph.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        }
    }
}
