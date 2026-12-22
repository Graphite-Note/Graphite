/**
 * File: HighlightColor.swift
 * --------------------------
 * Layer: Core
 * Description: The six colours a highlight can have, each written as a colour emoji right after the opening `==`
 *              (`==🔴Important==`), and how the emoji is found in a note's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import Foundation

/// A highlight's colour, written as its emoji right after the opening `==`: `==🔴Important==` is a red highlight. A
/// highlight without an emoji keeps the theme's highlight colour. The cases are in the order the menus list them.
public enum HighlightColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, blue, purple

    /// The emoji that writes the colour.
    public var emoji: String {
        switch self {
        case .red: "🔴"
        case .orange: "🟠"
        case .yellow: "🟡"
        case .green: "🟢"
        case .blue: "🔵"
        case .purple: "🟣"
        }
    }

    /// The colour's name in menus and for VoiceOver.
    public var title: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        }
    }

    private static let colorByEmojiScalar: [UInt32: HighlightColor] = Dictionary(
        uniqueKeysWithValues: allCases.compactMap { color in color.emoji.unicodeScalars.first.map { scalar in (scalar.value, color) } })

    /// VARIATION SELECTOR-16, which some keyboards put after an emoji; it belongs to the emoji's marker.
    private static let emojiPresentationSelector: unichar = 0xFE0F

    /// Whether `character` is a colour's emoji, with or without a variation selector.
    static func isColorEmoji(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { scalar in colorByEmojiScalar[scalar.value] != nil } ?? false
    }

    /// `text` without its highlights' `==` and the colour emoji after an opening one; an emoji elsewhere is text and stays.
    static func removingHighlightMarkers(from text: String) -> String {
        guard text.contains("==") else { return text }
        let source = text as NSString, output = NSMutableString()
        var location = 0, isInsideHighlight = false
        while location < source.length {
            let marker = source.range(of: "==", options: .literal, range: NSRange(location: location, length: source.length - location))
            guard marker.location != NSNotFound else { break }
            output.append(source.substring(with: NSRange(location: location, length: marker.location - location)))
            location = NSMaxRange(marker)
            isInsideHighlight.toggle()
            if isInsideHighlight, let emoji = emoji(at: location, in: source) { location += emoji.length }
        }
        output.append(source.substring(from: location))
        return output as String
    }

    /// The colour whose emoji starts at `location` of `text`, and how many UTF-16 units the emoji takes with a
    /// following variation selector; nil when no colour emoji is there.
    public static func emoji(at location: Int, in text: NSString) -> (color: HighlightColor, length: Int)? {
        guard location >= 0, location + 1 < text.length else { return nil }
        let leadUnit = text.character(at: location), trailUnit = text.character(at: location + 1)
        guard UTF16.isLeadSurrogate(leadUnit), UTF16.isTrailSurrogate(trailUnit) else { return nil }
        let scalarValue = 0x10000 + (UInt32(leadUnit) - 0xD800) << 10 + (UInt32(trailUnit) - 0xDC00)
        guard let color = colorByEmojiScalar[scalarValue] else { return nil }
        let hasSelector = location + 2 < text.length && text.character(at: location + 2) == emojiPresentationSelector
        return (color, hasSelector ? 3 : 2)
    }
}
