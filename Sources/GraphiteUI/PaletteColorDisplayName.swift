/**
 * File: PaletteColorDisplayName.swift
 * -----------------------------------
 * Layer: UI
 * Description: The name a menu shows for a palette colour: the colour's own name in title case, or, for a favourite colour
 *              that has none ("color-9", made by Add to Favorites), a name for its hue ("Teal") worked out from its hex.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

extension PaletteColor {
    /// What menus show and VoiceOver says: "Red" for `red`, "Teal" for a colour named `color-9` or not named at all. The stored
    /// name never changes (a note may refer to the colour by it, `~={color-9}text=~`), only what is shown.
    var displayName: String {
        isUnnamed ? PaletteColorHue.name(forHex: hex) : name.capitalized
    }

    /// Whether the colour has no name of its own: empty, or the `color-` and a number that Add to Favorites and Settings ›
    /// Colors give a new colour (`PaletteColorNames.unusedName`).
    var isUnnamed: Bool {
        guard !name.isEmpty else { return true }
        guard name.hasPrefix("color-") else { return false }
        let digits = name.dropFirst("color-".count)
        return !digits.isEmpty && digits.allSatisfy(\.isASCII) && digits.allSatisfy(\.isNumber)
    }
}

/// A plain word for a colour, as a person would say it, from its hex: gray, black or white where it has almost no color,
/// else the hue's name, Brown for a dark orange.
enum PaletteColorHue {
    static func name(forHex hex: String) -> String {
        guard let canonicalHex = TextColorMarkup.canonicalHex(hex), canonicalHex.count >= 7,
              let value = Int(canonicalHex.dropFirst().prefix(6), radix: 16) else { return "Color" }
        let red = Double((value >> 16) & 0xff) / 255, green = Double((value >> 8) & 0xff) / 255, blue = Double(value & 0xff) / 255
        let highest = max(red, green, blue), lowest = min(red, green, blue)
        let spread = highest - lowest
        let saturation = highest == 0 ? 0 : spread / highest
        if highest < 0.16 { return "Black" }
        if saturation < 0.14 { return highest > 0.9 ? "White" : "Gray" }
        var hue: Double
        switch highest {
        case red: hue = (green - blue) / spread
        case green: hue = (blue - red) / spread + 2
        default: hue = (red - green) / spread + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        switch hue {
        case 0..<15, 345...360: return "Red"
        case 15..<45: return highest < 0.65 ? "Brown" : "Orange"
        case 45..<70: return "Yellow"
        case 70..<165: return "Green"
        case 165..<195: return "Teal"
        case 195..<255: return "Blue"
        case 255..<290: return "Purple"
        default: return "Pink"
        }
    }
}
