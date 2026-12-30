/**
 * File: SeparateMarks.swift
 * -------------------------
 * Layer: Core
 * Description: Korean, Japanese, Cyrillic and Greek text whose marks are written as characters of their own, as text copied
 *              from a PDF can have them, read by search as its usual spelling.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation

/// `й` may be written as `и` and a mark after it, and a Korean syllable as its two or three letters. They look alike, but the
/// full-text index and the matcher compare the characters themselves. Latin letters need nothing: their accents are removed
/// from either spelling.
extension SearchTextTokens {
    /// The one character that `base` and the mark or Korean letter written after it make; nil when they make none.
    static func composed(_ base: Unicode.Scalar, with following: Unicode.Scalar) -> Unicode.Scalar? {
        switch following.value {
        case 0x300...0x345,                         // accents of Cyrillic and Greek letters
             0x1161...0x1175,                       // Korean vowels
             0x3099...0x309A:                       // Japanese voicing marks
            break
        case 0x11A8...0x11C2:
            // A final consonant after a syllable of two letters, which Foundation leaves apart. The syllables are in one
            // run from U+AC00, each pair followed by its 27 syllables with a final consonant, in their order.
            guard (0xAC00...0xD7A3).contains(base.value), (base.value - 0xAC00) % 28 == 0 else { return nil }
            return Unicode.Scalar(base.value + following.value - 0x11A7)
        default:
            return nil
        }
        var pair = String.UnicodeScalarView()
        pair.append(base)
        pair.append(following)
        let composition = String(pair).precomposedStringWithCanonicalMapping.unicodeScalars
        return composition.count == 1 ? composition.first : nil
    }

    /// `text` with such characters made one, or nil when it has none. The rest of the text stays as written.
    public static func composingSeparateMarks(in text: String) -> String? {
        guard mayHoldSeparateMarks(text) else { return nil }
        var scalars = String.UnicodeScalarView()
        var hasComposed = false
        for scalar in text.unicodeScalars {
            if let previous = scalars.last, !previous.isASCII, let character = composed(previous, with: scalar) {
                scalars.removeLast()
                scalars.append(character)
                hasComposed = true
            } else {
                scalars.append(scalar)
            }
        }
        return hasComposed ? String(scalars) : nil
    }

    /// Asked of every file the index reads, so its bytes are looked at, once: most text has no such mark or letter.
    private static func mayHoldSeparateMarks(_ text: String) -> Bool {
        var beforePrevious: UInt8 = 0, previous: UInt8 = 0
        for byte in text.utf8 {
            // U+0300 to U+036F, after a character outside ASCII: after an ASCII one it is a Latin accent.
            if beforePrevious >= 0x80, previous == 0xCC || (previous == 0xCD && byte < 0xB0) { return true }
            // U+1140 to U+11FF, which holds the Korean vowels and final consonants.
            if beforePrevious == 0xE1, previous >= 0x85, previous <= 0x87 { return true }
            // U+3099 and U+309A.
            if beforePrevious == 0xE3, previous == 0x82, byte == 0x99 || byte == 0x9A { return true }
            beforePrevious = previous
            previous = byte
        }
        return false
    }
}
