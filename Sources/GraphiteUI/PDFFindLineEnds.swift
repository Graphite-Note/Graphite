/**
 * File: PDFFindLineEnds.swift
 * ---------------------------
 * Layer: UI
 * Description: Finds the text typed in the find field where a page of a PDF breaks it over two or more of its lines, at
 *              a space or with a hyphen inside a word.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import Foundation

/// PDFKit's find compares the text typed with the page's text as it stands, with a line break where each line ends and
/// the hyphen that cuts a word there. Here the page is read as its sentences run on: a line's end is a space, and a word
/// cut by a hyphen is whole again. The page's text is at hand when PDFKit has just searched it, and one pass over 6,600
/// characters takes about 0.1 ms (measured on 300 pages).
enum PDFFindLineEnds {
    /// Hyphen-minus, soft hyphen and hyphen.
    private static let hyphens: Set<UInt16> = [0x2D, 0xAD, 0x2010]
    private static let lineBreaks: Set<UInt16> = [0x0A, 0x0D]
    private static let spaces: Set<UInt16> = [0x20, 0x09, 0xA0]

    /// What a hyphen at a line's end is, which the page does not say.
    private enum HyphenAtLineEnd {
        /// It cuts a word ("tran-" "sistor"), unless a digit or a sign is beside it ("16-" "bit").
        case cutsWord
        /// It is the word's own ("low-" "pass").
        case belongsToWord
        /// It ends its word, and a space follows ("pre-" "and post-processing").
        case endsWord
    }

    /// The page's text on one line, with the place of each of its UTF-16 units in the page's own text.
    private struct RunOnText {
        var units: [UInt16] = []
        var offsets: [Int] = []

        init(_ pageUnits: [UInt16], hyphenAtLineEnd: HyphenAtLineEnd) {
            units.reserveCapacity(pageUnits.count)
            offsets.reserveCapacity(pageUnits.count)
            var index = 0
            while index < pageUnits.count {
                let unit = pageUnits[index]
                guard lineBreaks.contains(unit) else {
                    units.append(unit)
                    offsets.append(index)
                    index += 1
                    continue
                }
                while let last = units.last, spaces.contains(last) { removeLast() }
                let lineEnd = index
                while index < pageUnits.count, lineBreaks.contains(pageUnits[index]) || spaces.contains(pageUnits[index]) { index += 1 }
                // After a space it is a dash, and two of them are one too.
                if hyphenAtLineEnd != .endsWord, let last = units.last, hyphens.contains(last), units.count > 1, index < pageUnits.count,
                   case let unitBefore = units[units.count - 2], !spaces.contains(unitBefore), !hyphens.contains(unitBefore) {
                    if hyphenAtLineEnd == .cutsWord, Self.isLetter(unitBefore), Self.isLetter(pageUnits[index]) { removeLast() }
                } else {
                    units.append(0x20)
                    offsets.append(lineEnd)
                }
            }
        }

        private mutating func removeLast() {
            units.removeLast()
            offsets.removeLast()
        }

        private static func isLetter(_ unit: UInt16) -> Bool {
            Unicode.Scalar(unit).map { scalar in scalar.properties.isAlphabetic } ?? false
        }
    }

    /// The places in `pageText`, in UTF-16 units and the order of the text, where one of `wordings` goes on over the end
    /// of a line. A match inside one line is PDFKit's to find.
    static func ranges(of wordings: [String], in pageText: String, options: NSString.CompareOptions) -> [NSRange] {
        let pageUnits = Array(pageText.utf16)
        guard pageUnits.contains(where: { unit in lineBreaks.contains(unit) }) else { return [] }
        let hasHyphen = wordings.contains { wording in wording.utf16.contains { unit in hyphens.contains(unit) } }
        var found: Set<NSRange> = []
        for hyphenAtLineEnd in hasHyphen ? [HyphenAtLineEnd.cutsWord, .belongsToWord, .endsWord] : [.cutsWord] {
            let runOnText = RunOnText(pageUnits, hyphenAtLineEnd: hyphenAtLineEnd)
            let text = NSString(string: String(decoding: runOnText.units, as: UTF16.self))
            for wording in wordings {
                var searchedLength = 0
                while searchedLength < text.length {
                    let match = text.range(of: wording, options: options, range: NSRange(location: searchedLength, length: text.length - searchedLength))
                    guard match.location != NSNotFound, match.length > 0 else { break }
                    searchedLength = NSMaxRange(match)
                    let start = runOnText.offsets[match.location], end = runOnText.offsets[searchedLength - 1] + 1
                    if pageUnits[start..<end].contains(where: { unit in lineBreaks.contains(unit) }) {
                        found.insert(NSRange(location: start, length: end - start))
                    }
                }
            }
        }
        return found.sorted { first, second in first.location < second.location }
    }
}
#endif
