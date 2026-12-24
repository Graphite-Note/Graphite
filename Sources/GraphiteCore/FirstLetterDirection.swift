/**
 * File: FirstLetterDirection.swift
 * --------------------------------
 * Layer: Core
 * Description: The side a text starts from, which its first letter decides, as in a Web page (`dir="auto"`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// The direction of a text's first letter. Signs, digits and emoji have none.
public enum FirstLetterDirection: Equatable, Sendable {
    case leftToRight, rightToLeft

    /// The direction of the first letter of `text`; nil without one.
    public init?(of text: String) {
        guard let direction = text.unicodeScalars.lazy.compactMap(Self.direction).first else { return nil }
        self = direction
    }

    /// The direction of the first letter of a title; without one, that of the vault: from right to left where Obsidian's
    /// "Right-to-left" is on.
    public init(ofTitle title: String, inVaultFromRightToLeft runsFromRightToLeft: Bool) {
        self = Self(of: title) ?? (runsFromRightToLeft ? .rightToLeft : .leftToRight)
    }

    /// The direction of the first letter in `range` of `source`; nil without one.
    public init?(in range: NSRange, of source: NSString) {
        var location = range.location
        while location < NSMaxRange(range) {
            let character = source.character(at: location)
            location += 1
            var scalar = Unicode.Scalar(character)
            if UTF16.isLeadSurrogate(character), location < NSMaxRange(range), UTF16.isTrailSurrogate(source.character(at: location)) {
                scalar = UTF16.decode(UTF16.EncodedScalar([character, source.character(at: location)]))
                location += 1
            }
            if let direction = scalar.flatMap(Self.direction) {
                self = direction
                return
            }
        }
        return nil
    }

    /// Whether `text` may hold a letter that runs from right to left, told by the first byte of its characters: quick over
    /// a whole note, and never wrong in saying no.
    public static func mayRunFromRightToLeft(_ text: String) -> Bool {
        text.utf8.contains { byte in (0xD6...0xE0).contains(byte) || byte == 0xEF || byte == 0xF0 }
    }

    /// The direction a text beginning with `scalar` runs in; nil for a character that is no letter. From right to left run
    /// Hebrew, Arabic, Syriac, Thaana, N'Ko and the older scripts written that way.
    private static func direction(of scalar: Unicode.Scalar) -> FirstLetterDirection? {
        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A: .leftToRight
        case 0..<0xAA: nil
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            scalar.properties.isAlphabetic ? .rightToLeft : nil
        default: scalar.properties.isAlphabetic ? .leftToRight : nil
        }
    }
}
