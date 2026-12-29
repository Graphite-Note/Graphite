/**
 * File: PDFReferencePlace.swift
 * -----------------------------
 * Layer: Apple
 * Description: Finds where a PDF value's text names other objects, such as `12 0 R`, and not where a string or a name only
 *              looks like it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import Foundation

/// A reference to an object in the text of a PDF value.
struct PDFReferencePlace: Equatable {
    /// The object's number.
    let number: Int
    /// From the number to the end of `R`.
    let range: Range<Int>

    /// Longer digits are no object's number.
    private static let maximumDigitCount = 12

    static func places(in text: [UInt8]) -> [PDFReferencePlace] {
        var places: [PDFReferencePlace] = [], position = 0
        while position < text.count {
            let byte = text[position]
            if PDFSyntaxScanner.isRegular(byte) {
                if let place = place(at: position, in: text) {
                    places.append(place)
                    position = place.range.upperBound
                } else {
                    position = end(ofRegularTextAt: position, in: text)
                }
            } else {
                position = end(ofDelimitedTextAt: position, in: text)
            }
        }
        return places
    }

    private static func place(at start: Int, in text: [UInt8]) -> PDFReferencePlace? {
        guard let number = digits(at: start, in: text), let generationStart = afterWhitespace(number.end, in: text),
              let generation = digits(at: generationStart, in: text), let keyword = afterWhitespace(generation.end, in: text),
              keyword < text.count, text[keyword] == UInt8(ascii: "R"),
              end(ofRegularTextAt: keyword, in: text) == keyword + 1 else { return nil }
        return PDFReferencePlace(number: number.value, range: start..<(keyword + 1))
    }

    /// A whole number that begins at `start`.
    private static func digits(at start: Int, in text: [UInt8]) -> (value: Int, end: Int)? {
        let end = end(ofRegularTextAt: start, in: text)
        guard end > start, end - start <= maximumDigitCount else { return nil }
        var value = 0
        for byte in text[start..<end] {
            guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return (value, end)
    }

    private static func afterWhitespace(_ start: Int, in text: [UInt8]) -> Int? {
        var end = start
        while end < text.count, PDFSyntaxScanner.isWhitespace(text[end]) { end += 1 }
        return end > start ? end : nil
    }

    private static func end(ofRegularTextAt start: Int, in text: [UInt8]) -> Int {
        var end = start
        while end < text.count, PDFSyntaxScanner.isRegular(text[end]) { end += 1 }
        return end
    }

    /// Past a string, a name or a comment, or the one character that is none of them.
    private static func end(ofDelimitedTextAt start: Int, in text: [UInt8]) -> Int {
        switch text[start] {
        case UInt8(ascii: "("): end(ofStringAt: start, in: text)
        case UInt8(ascii: "<") where start + 1 < text.count && text[start + 1] == UInt8(ascii: "<"): start + 2
        case UInt8(ascii: "<"): text[start...].firstIndex(of: UInt8(ascii: ">")) ?? text.count
        case UInt8(ascii: "%"): text[start...].firstIndex { byte in byte == 0x0A || byte == 0x0D } ?? text.count
        case UInt8(ascii: "/"): end(ofRegularTextAt: start + 1, in: text)
        default: start + 1
        }
    }

    /// Past the parenthesis that closes a string; one after a backslash closes nothing.
    private static func end(ofStringAt start: Int, in text: [UInt8]) -> Int {
        var depth = 0, position = start
        repeat {
            switch text[position] {
            case UInt8(ascii: "\\"): position += 1
            case UInt8(ascii: "("): depth += 1
            case UInt8(ascii: ")"): depth -= 1
            default: break
            }
            position += 1
        } while depth > 0 && position < text.count
        return min(position, text.count)
    }
}
