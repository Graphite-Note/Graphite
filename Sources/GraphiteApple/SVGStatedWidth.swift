/**
 * File: SVGStatedWidth.swift
 * --------------------------
 * Layer: Apple
 * Description: Reads the width an SVG file gives itself, in points, from its first element alone, so an icon inside a
 *              line of text is as wide as Obsidian shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation

/// An SVG is drawn at any number of pixels, so its picture does not tell how wide it is meant to be: its `width` does.
final class SVGStatedWidth: NSObject, XMLParserDelegate {
    /// CSS pixels in each unit a length can have, `em` at the size a browser starts with. A CSS pixel is shown as a point.
    private static let pointsByUnit: [String: Double] = [
        "": 1, "px": 1, "pt": 96.0 / 72, "pc": 16, "in": 96, "cm": 96 / 2.54, "mm": 96 / 25.4, "em": 16, "rem": 16, "ex": 8,
    ]

    private var width: Double?

    /// The width of the SVG file at `location`; nil when it states none (`100%`, or only a view box), which a browser shows
    /// as wide as there is room, and when it cannot be read. Only the start of the file is read.
    static func points(ofFileAt location: URL) -> Double? {
        guard let stream = InputStream(url: location) else { return nil }
        let statedWidth = SVGStatedWidth()
        let parser = XMLParser(stream: stream)
        parser.shouldProcessNamespaces = true
        parser.delegate = statedWidth
        parser.parse()
        return statedWidth.width
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if elementName == "svg" { width = attributes["width"].flatMap(Self.points(ofLength:)) }
        parser.abortParsing()
    }

    /// `24`, `24px` or `10 mm` in points; nil for a share of the room there is, as in `100%`, and for no width at all.
    private static func points(ofLength text: String) -> Double? {
        let scanner = Scanner(string: text)
        guard let number = scanner.scanDouble(), number.isFinite, number > 0 else { return nil }
        let unit = text[scanner.currentIndex...].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return pointsByUnit[unit].map { points in number * points }
    }
}
