/**
 * File: ReadingInlineHTMLStyle.swift
 * ----------------------------------
 * Layer: Core
 * Description: The text size and color an HTML tag of a note gives its text: <small>, <big>, <font size color>, style="font-size; color".
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation

/// The look an HTML tag gives its text in the reading view, as a browser draws it: a font
/// scaled from the text around it (`<small>`, `<big>`, `<font size="2">`, a `font-size` in a
/// `style`) and a color (`<font color>`, a `color` in a `style`). Sizes in pixels and points
/// are read against Obsidian's 16-pixel text, so the note's text size scales them as it
/// scales the rest of the note.
struct ReadingInlineHTMLStyle: Equatable {
    /// The factor the text's font is scaled by; nil keeps its size.
    var fontScale: Double?
    /// `#rrggbb` or `#rrggbbaa`; nil keeps its color.
    var colorHex: String?

    var isEmpty: Bool { fontScale == nil && colorHex == nil }

    /// Obsidian's text size in CSS pixels, against which pixel sizes are read.
    private static let obsidianTextPixels = 16.0
    /// A browser's factor for `smaller` and `larger`, and so for `<small>` and `<big>`.
    private static let relativeSizeStep = 1.2
    /// The sizes a scale is kept within, so a note's text stays readable and on the page.
    private static let scaleLimits = 0.5...4.0
    private static let attributePattern = ReadingInlineHTMLStylePattern.attributePattern.compiled()

    /// CSS's absolute size keywords, in pixels.
    private static let keywordPixels: [String: Double] = [
        "xx-small": 9, "x-small": 10, "small": 13, "medium": 16, "large": 18, "x-large": 24, "xx-large": 32, "xxx-large": 48,
    ]
    /// `<font size="1">` to `<font size="7">`, in pixels.
    private static let fontElementPixels: [Double] = [10, 13, 16, 18, 24, 32, 48]

    /// The look `<tagName attributes>` gives its text; empty for a tag that changes neither.
    static func style(ofTag tagName: String, attributes: String) -> ReadingInlineHTMLStyle {
        var style = ReadingInlineHTMLStyle()
        switch tagName {
        case "small": style.fontScale = 1 / relativeSizeStep
        case "big": style.fontScale = relativeSizeStep
        default: break
        }
        let attributeValues = attributeValuesByName(in: attributes)
        if tagName == "font" {
            if let size = attributeValues["size"] { style.fontScale = fontElementScale(size) ?? style.fontScale }
            if let color = attributeValues["color"] { style.colorHex = colorHex(color) ?? style.colorHex }
        }
        for declaration in (attributeValues["style"] ?? "").split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let value = parts[1].replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespaces)
            switch parts[0].trimmingCharacters(in: .whitespaces).lowercased() {
            case "font-size": style.fontScale = cascadingSheetsScale(value) ?? style.fontScale
            case "color": style.colorHex = colorHex(value) ?? style.colorHex
            default: continue
            }
        }
        if let scale = style.fontScale { style.fontScale = min(max(scale, scaleLimits.lowerBound), scaleLimits.upperBound) }
        return style
    }

    /// A tag's attributes by lowercased name, values unquoted.
    private static func attributeValuesByName(in attributes: String) -> [String: String] {
        guard !attributes.isEmpty else { return [:] }
        let source = attributes as NSString
        var valuesByName: [String: String] = [:]
        for match in attributePattern.matches(in: attributes, range: NSRange(location: 0, length: source.length)) {
            let name = source.substring(with: match.range(at: 1)).lowercased()
            let valueGroup = (2...4).first { group in match.range(at: group).location != NSNotFound }
            valuesByName[name] = valueGroup.map { group in source.substring(with: match.range(at: group)) } ?? ""
        }
        return valuesByName
    }

    /// A CSS `font-size` as a factor of the text around it: a keyword, or a number of
    /// `px`, `pt`, `em`, `rem` or `%`. Nil for a size CSS would not read.
    static func cascadingSheetsScale(_ value: String) -> Double? {
        let size = value.lowercased()
        if let pixels = keywordPixels[size] { return pixels / obsidianTextPixels }
        if size == "smaller" { return 1 / relativeSizeStep }
        if size == "larger" { return relativeSizeStep }
        let units: [(suffix: String, factor: Double)] = [("rem", 1), ("em", 1), ("px", 1 / obsidianTextPixels), ("pt", 4 / 3 / obsidianTextPixels), ("%", 0.01)]
        for unit in units where size.hasSuffix(unit.suffix) {
            guard let number = Double(size.dropLast(unit.suffix.count).trimmingCharacters(in: .whitespaces)), number > 0 else { return nil }
            return number * unit.factor
        }
        return nil
    }

    /// `<font size>`: 1 to 7, or a step up or down from 3 (`+1`, `-2`).
    private static func fontElementScale(_ value: String) -> Double? {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard let number = Int(text.hasPrefix("+") ? String(text.dropFirst()) : text) else { return nil }
        let size = text.hasPrefix("+") || text.hasPrefix("-") ? 3 + number : number
        return fontElementPixels[min(max(size, 1), 7) - 1] / obsidianTextPixels
    }

    /// A CSS color as `#rrggbb` or `#rrggbbaa`; nil for a theme variable or text CSS would reject.
    private static func colorHex(_ value: String) -> String? {
        guard case .rgba(let red, let green, let blue, let alpha) = BaseColorParsing.color(from: value) else { return nil }
        let components = alpha < 1 ? [red, green, blue, alpha] : [red, green, blue]
        return "#" + components.map { component in String(format: "%02x", Int((component * 255).rounded())) }.joined()
    }
}

/// The constant patterns of `ReadingInlineHTMLStyle`; `StaticPatternTests` compiles every case.
enum ReadingInlineHTMLStylePattern: String, StaticPatternSet {
    /// One attribute: its name (group 1) and its value in double quotes, single quotes or none (groups 2 to 4).
    case attributePattern = #"([A-Za-z][A-Za-z0-9-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
}
