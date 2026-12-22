/**
 * File: NotePDFLinkMatching.swift
 * -------------------------------
 * Layer: UI
 * Description: Finds where each web link of a printed block was drawn, from the text of the pages the block is on: the
 *              place whose neighbouring words are those around the link in the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Finds a block's links in the text of its pages. A page's text says nothing of links, so a link is known by its words
/// and by the words around them: "here" is also in "There", and every item of a list can have a link called "PDF".
struct NotePDFLinkMatching {
    /// A place the link's words are written: the page, as an index of the block's pages, and the characters.
    struct Place: Equatable {
        let pagePosition: Int
        let range: NSRange
    }

    /// The text of each page the block is on, in order.
    private let pageTexts: [NSString]
    /// The characters of each page a link was found at.
    private var takenCharacters: [IndexSet]
    /// The places of each link text already looked for: a list can write the same one hundreds of times.
    private var placesByText: [String: [Place]] = [:]

    init(pageTexts: [NSString]) {
        self.pageTexts = pageTexts
        takenCharacters = pageTexts.map { _ in IndexSet() }
    }

    /// The place of the block's next link: of those no link before it took, the one with the most of the link's
    /// neighbouring letters around it, the first of equal ones. Nil when its words are nowhere in the block, or only
    /// inside longer words among other neighbours.
    /// - Parameter isInBlock: Whether a place is inside the block's own area of its page.
    mutating func takePlace(of link: NotePDFWebLink, isInBlock: (Place) -> Bool) -> Place? {
        var candidatesByLikeness: [Int: [Place]] = [:]
        for place in places(of: link.text) where !takenCharacters[place.pagePosition].intersects(integersIn: place.range.lowerBound..<place.range.upperBound) {
            let likeness = likeness(of: place, to: link)
            if likeness > 0 { candidatesByLikeness[likeness, default: []].append(place) }
        }
        for likeness in candidatesByLikeness.keys.sorted(by: >) {
            guard let place = candidatesByLikeness[likeness]?.first(where: isInBlock) else { continue }
            takenCharacters[place.pagePosition].insert(integersIn: place.range.lowerBound..<place.range.upperBound)
            return place
        }
        return nil
    }

    /// How well a place fits: twice the letters and digits its neighbours share with the link's, plus one when the words
    /// stand alone there.
    private func likeness(of place: Place, to link: NotePDFWebLink) -> Int {
        let pageText = pageTexts[place.pagePosition]
        let start = place.range.lowerBound, end = place.range.upperBound
        let sharedBefore = Self.sharedCount(link.lettersBefore.reversed(), at: stride(from: start - 1, through: 0, by: -1), of: pageText)
        let sharedAfter = Self.sharedCount(link.lettersAfter, at: stride(from: end, to: pageText.length, by: 1), of: pageText)
        let standsAlone = (start == 0 || !Self.isLetterOrDigit(pageText.character(at: start - 1)))
            && (end == pageText.length || !Self.isLetterOrDigit(pageText.character(at: end)))
        return 2 * (sharedBefore + sharedAfter) + (standsAlone ? 1 : 0)
    }

    /// How many of `letters` are written one after another at `positions` of the page's text. Its spaces, bullets and other
    /// marks are passed over: the page has bullets and line breaks that the note's text has not.
    private static func sharedCount(_ letters: some Sequence<UInt16>, at positions: some Sequence<Int>, of pageText: NSString) -> Int {
        var count = 0
        var remainingPositions = positions.makeIterator()
        for letter in letters {
            var character: UInt16?
            while let position = remainingPositions.next() {
                let written = pageText.character(at: position)
                guard isLetterOrDigit(written) else { continue }
                character = written
                break
            }
            guard character == letter else { return count }
            count += 1
        }
        return count
    }

    /// Whether a UTF-16 unit is a letter, a digit or a mark over one; half of a surrogate pair, as of an emoji, is not.
    static func isLetterOrDigit(_ unit: UInt16) -> Bool {
        Unicode.Scalar(unit).map { scalar in CharacterSet.alphanumerics.contains(scalar) } ?? false
    }

    private mutating func places(of text: String) -> [Place] {
        if let found = placesByText[text] { return found }
        let found = pageTexts.enumerated().flatMap { pagePosition, pageText in
            Self.occurrences(of: text, in: pageText).map { range in Place(pagePosition: pagePosition, range: range) }
        }
        placesByText[text] = found
        return found
    }

    /// Every place `text` is written in the page's text, in reading order, also where a line ends inside it: PDFKit reads
    /// a line break in place of a space there, and between two letters of a long address.
    private static func occurrences(of text: String, in pageText: NSString) -> [NSRange] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let pattern = words.map { word in
            word.map { character in NSRegularExpression.escapedPattern(for: String(character)) }.joined(separator: "\\n?")
        }.joined(separator: "\\s+")
        do {
            return try NSRegularExpression(pattern: pattern).matches(in: pageText as String, range: NSRange(location: 0, length: pageText.length)).map(\.range)
        } catch { return [] } // Escaped letters with whitespace between them always make a pattern.
    }
}
