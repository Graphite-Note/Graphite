/**
 * File: SVGUnreadableValueRemoval.swift
 * -------------------------------------
 * Layer: Apple
 * Description: Leaves out of an SVG file the attributes and elements that keep SwiftDraw from reading it, as a browser
 *              leaves out what it does not understand and draws the rest.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import Foundation

/// SwiftDraw reads a file whole or not at all: one value it does not know, such as `mask="none"`, `fill="inherit"` or
/// `stroke-linejoin="square"`, or one shape without a size, and there is no picture. SVG has such a value ignored.
///
/// The reader itself says what it cannot read, so nothing here lists which values it knows. First each different styling
/// value of the file is tried on an element of its own, then the elements without the values that failed, many at a time.
/// Only a file that could not be read comes here (`SVGImageRenderer`).
struct SVGUnreadableValueRemoval {
    /// Trying costs a reading each time. A file with more to find than this stays unreadable.
    private static let maximumReadingCount = 2_000
    /// The attributes that style an element. They repeat all over a file, so their values are tried once, before the elements.
    private static let stylingAttributes: Set<String> = [
        "clip-path", "clip-rule", "color", "display", "fill", "fill-opacity", "fill-rule", "filter", "font-family", "font-size", "font-weight",
        "mask", "opacity", "stroke", "stroke-dasharray", "stroke-dashoffset", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit",
        "stroke-opacity", "stroke-width", "text-anchor", "transform", "visibility",
    ]

    private struct TooManyReadings: Error {}

    private let canRead: (Data) -> Bool
    private var readingCount = 0
    /// What an element is tried in: the file up to its root, for the entities it declares, and a root with every namespace.
    private var opening = Data()

    /// - Parameter canRead: Whether the reader makes a picture of these bytes.
    init(canRead: @escaping (Data) -> Bool) { self.canRead = canRead }

    /// The file without what cannot be read; nil when it still cannot be read then. Throws only when its task is cancelled.
    ///
    /// A file goes through `SVGDocumentCheck` first. What is tried here names no more parts than the file does, so it
    /// cannot contain itself either.
    mutating func readableFile(from fileData: Data) throws -> Data? {
        var document = SVGMarkup(fileData)
        guard let root = document.tags.first(where: { tag in tag.kind != .end }), root.name == "svg" else { return nil }
        opening = fileData.prefix(root.range.lowerBound) + Data("<svg width=\"1\" height=\"1\"\(document.namespaceDeclarations)>".utf8)
        do {
            Self.writeSizesOfInnerDrawings(in: &document)
            try removeStylingValues(from: &document)
            try removeUnreadableElements(from: &document)
        } catch is TooManyReadings {
            return nil
        }
        let readable = document.fileData
        return canRead(readable) ? readable : nil
    }

    // MARK: Drawings inside the drawing

    /// Writes how large an `svg` inside the root is when it has no size or one in percent, which SwiftDraw resolves against
    /// nothing: as large as the root, or that part of it.
    private static func writeSizesOfInnerDrawings(in document: inout SVGMarkup) {
        guard let root = document.tags.firstIndex(where: { tag in tag.kind != .end }) else { return }
        let viewBox = (document.tags[root].text(of: "viewBox") ?? "").split { sign in sign.isWhitespace || sign == "," }.compactMap { part in Double(part) }
        for (name, viewBoxPosition) in [("width", 2), ("height", 3)] {
            let rootLength = viewBox.count == 4 ? viewBox[viewBoxPosition] : document.tags[root].text(of: name).flatMap { text in Scanner(string: text).scanDouble() }
            guard let rootLength else { continue }
            for position in document.tags.indices where position != root && document.tags[position].kind != .end && document.tags[position].name == "svg" {
                let length = document.tags[position].text(of: name) ?? "100%"
                guard length.hasSuffix("%"), let percentage = Scanner(string: length).scanDouble() else { continue }
                document.tags[position].changeAttributes { attributes in
                    attributes.filter { attribute in attribute.name != name } + [SVGMarkup.Attribute(name: name, quotedValue: "\"\(rootLength * percentage / 100)\"")]
                }
            }
        }
    }

    // MARK: Styling

    private mutating func removeStylingValues(from document: inout SVGMarkup) throws {
        let styling = Set(document.tags.flatMap(\.attributes).flatMap { attribute -> [SVGMarkup.Attribute] in
            if attribute.name == "style" { return attribute.styleDeclarations }
            return Self.stylingAttributes.contains(attribute.name) ? [attribute] : []
        })
        let unreadable = Set(try unreadableParts(of: styling.map { attribute in (attribute, "<g \(attribute.markup)/>") }))
        guard !unreadable.isEmpty else { return }
        for position in document.tags.indices {
            document.tags[position].changeAttributes { attributes in
                attributes.compactMap { attribute in
                    guard attribute.name == "style" else { return unreadable.contains(attribute) ? nil : attribute }
                    let declarations = attribute.styleDeclarations
                    let kept = declarations.filter { declaration in !unreadable.contains(declaration) }
                    return kept.count == declarations.count ? attribute : SVGMarkup.Attribute(styleDeclarations: kept)
                }
            }
        }
    }

    // MARK: Elements

    private mutating func removeUnreadableElements(from document: inout SVGMarkup) throws {
        var positions: [String: [Int]] = [:]
        // The root is not tried as an element: its size may follow from its view box.
        let root = document.tags.firstIndex { tag in tag.kind != .end }
        for (position, tag) in document.tags.enumerated() where tag.kind != .end && position != root && !tag.name.contains(":") {
            positions[tag.emptyElementMarkup, default: []].append(position)
        }
        for markup in try unreadableParts(of: positions.keys.sorted().map { markup in (markup, markup) }) {
            guard let samePositions = positions[markup], let position = samePositions.first else { continue }
            var tag = document.tags[position]
            try removeAttributes(from: &tag)
            for samePosition in samePositions {
                document.tags[samePosition].changeAttributes { _ in tag.attributes }
                if tag.name != document.tags[samePosition].name { document.renameElement(at: samePosition, to: tag.name) }
            }
        }
    }

    /// Leaves out the attribute the element cannot be read with. When it is one it cannot be read without, such as the width
    /// of a rectangle, the element becomes one that draws nothing and whose parts can still be named.
    private mutating func removeAttributes(from tag: inout SVGMarkup.Tag) throws {
        for position in tag.attributes.indices {
            var shorterTag = tag
            shorterTag.changeAttributes { attributes in
                var attributes = attributes
                attributes.remove(at: position)
                return attributes
            }
            if try isReadable([shorterTag.emptyElementMarkup]) {
                tag = shorterTag
                return
            }
        }
        tag.name = "defs"
        tag.changeAttributes { attributes in attributes.filter { attribute in attribute.name == "id" } }
    }

    // MARK: Trying

    /// The parts whose markup cannot be read, found by halving, as most can be.
    private mutating func unreadableParts<Part>(of parts: [(part: Part, markup: String)]) throws -> [Part] {
        var unreadable: [Part] = []
        var remaining = parts.isEmpty ? [] : [parts[...]]
        while let group = remaining.popLast() {
            guard try !isReadable(group.map(\.markup)) else { continue }
            if group.count == 1 {
                unreadable.append(contentsOf: group.map(\.part))
            } else {
                let middle = group.startIndex + group.count / 2
                remaining.append(group[middle...])
                remaining.append(group[..<middle])
            }
        }
        return unreadable
    }

    private mutating func isReadable(_ elements: [String]) throws -> Bool {
        try Task.checkCancellation()
        guard readingCount < Self.maximumReadingCount else { throw TooManyReadings() }
        readingCount += 1
        return canRead(opening + Data((elements.joined() + "</svg>").utf8))
    }
}
