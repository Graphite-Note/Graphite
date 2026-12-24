/**
 * File: MathSnippetTriggerText.swift
 * ----------------------------------
 * Layer: Core
 * Description: Whether a note's text ends with a snippet's trigger, as written or with the capital a keyboard gives the
 *              first letter of a sentence.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

extension NSString {
    /// Whether the text up to `cursor`, with `typed` after it, ends with a trigger.
    func ends(with units: [UInt16], typed: String, at cursor: Int) -> Bool {
        var expected = units[...]
        for typedUnit in typed.utf16.reversed() {
            guard let last = expected.popLast() else { return true }
            if last != typedUnit { return false }
        }
        guard expected.count <= cursor else { return false }
        var location = cursor
        while let last = expected.popLast() {
            location -= 1
            if character(at: location) != last { return false }
        }
        return true
    }

    /// Whether the text ends with a trigger of two letters or more whose first is a capital only because it starts a sentence.
    func endsWithSentenceCapital(of units: [UInt16], typed: String, at cursor: Int) -> Bool {
        let start = cursor + typed.utf16.count - units.count
        guard let first = units.first, (UInt16(UInt8(ascii: "a"))...UInt16(UInt8(ascii: "z"))).contains(first), start >= 0, start < cursor else { return false }
        let capital = first - UInt16(UInt8(ascii: "a") - UInt8(ascii: "A"))
        return character(at: start) == capital && ends(with: [capital] + units.dropFirst(), typed: typed, at: cursor) && isSentenceStart(start)
    }

    /// Whether a sentence begins at `location`: nothing but marks and spaces before it in its line, or since a full stop.
    private func isSentenceStart(_ location: Int) -> Bool {
        var location = location, isAfterSpace = false
        while location > 0 {
            // Half of an emoji is no letter.
            let scalar = Unicode.Scalar(character(at: location - 1)) ?? " "
            if CharacterSet.newlines.contains(scalar) { return true }
            if CharacterSet.alphanumerics.contains(scalar) { return false }
            if scalar == "." || scalar == "!" || scalar == "?" { return isAfterSpace }
            isAfterSpace = CharacterSet.whitespaces.contains(scalar) || isAfterSpace
            location -= 1
        }
        return true
    }
}
