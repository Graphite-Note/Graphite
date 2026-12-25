/**
 * File: NoteFrontmatterArrangement.swift
 * --------------------------------------
 * Layer: Core
 * Description: Moving a note's properties into another order, and moving its cover's picture up and down, as one edit
 *              of the frontmatter that keeps each property's lines (its value's YAML and the comments after it) as
 *              written.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation

public enum NoteFrontmatterArrangement {
    /// The edit that moves the property `key` to `position` among the note's properties (0 is the first), its lines
    /// moving whole. Nil when the property is not there or already at that place, or when the YAML is written in a way
    /// whose lines cannot be matched to its properties (a flow mapping, an indented root), where a move could not be
    /// checked.
    public static func movingProperty(_ key: String, toPosition position: Int, in noteText: String, selection: NSRange) -> MarkdownTextEdit? {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0, var properties = NoteFrontmatterEdit.parsedProperties(inFrontmatter: source.substring(to: frontmatterLength)),
              let fromIndex = properties.firstIndex(where: { property in property.key == key }) else { return nil }
        let toIndex = min(max(position, 0), properties.count - 1)
        properties.insert(properties.remove(at: fromIndex), at: toIndex)
        guard let rearranged = rearranged(noteText, toOrderOf: properties) else { return nil }
        return NoteFrontmatterEdit.edit(from: noteText, to: rearranged, selection: selection)
    }

    /// The note's text with its properties in the order of `properties`, each property's lines moving whole, when
    /// `properties` are the note's own (the same names and values, read with `declaredTypes`) in another order. Nil
    /// otherwise, and when the YAML's lines cannot be matched to its properties.
    public static func rearranged(_ noteText: String, toOrderOf properties: [NoteProperty], declaredTypes: [String: PropertyType] = [:]) -> String? {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0 else { return nil }
        let frontmatter = source.substring(to: frontmatterLength)
        guard let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter, // Unreadable YAML is not moved.
              let current = NoteProperties.parse(yaml, declaredTypes: declaredTypes),
              current != properties, holdTheSame(current, properties),
              // Two keys that read as one name (`1:` and `"1":`) cannot be told apart by name: nothing is moved.
              Set(current.map(\.key)).count == current.count,
              let layout = EntryLayout(frontmatter: frontmatter, keys: current.map(\.key)) else { return nil }
        let blocksByKey = Dictionary(uniqueKeysWithValues: zip(current.map(\.key), layout.entryBlocks))
        let rearrangedFrontmatter = layout.opening + properties.compactMap { property in blocksByKey[property.key] }.joined() + layout.closing
        // The moved YAML must read back as the same properties in the new order, or nothing is written. Both are read with
        // the last line's break, which `frontmatter` leaves out: without it a text block (`desc: |`) at the end has another
        // value than anywhere else.
        guard let wholeProperties = NoteProperties.parse(yaml + "\n", declaredTypes: declaredTypes),
              let movedYAML = try? MarkdownSemantics.parse(rearrangedFrontmatter).frontmatter, // Unreadable after the move: nothing written.
              let movedProperties = NoteProperties.parse(movedYAML + "\n", declaredTypes: declaredTypes),
              movedProperties.map(\.key) == properties.map(\.key), holdTheSame(movedProperties, wholeProperties) else { return nil }
        return rearrangedFrontmatter + source.substring(from: frontmatterLength)
    }

    /// Whether both lists have the same names with the same values, in any order. A `.nan` is the same as another here.
    private static func holdTheSame(_ leftProperties: [NoteProperty], _ rightProperties: [NoteProperty]) -> Bool {
        let rightValues = Dictionary(rightProperties.map { property in (property.key, property.value) }, uniquingKeysWith: { firstValue, _ in firstValue })
        return leftProperties.count == rightProperties.count && rightValues.count == rightProperties.count && leftProperties.allSatisfy { property in
            rightValues[property.key].map { value in NoteProperties.isSameValue(property.value, value) } ?? false
        }
    }

    /// The frontmatter as lines: the opening `---` with any lines before the first property, each property's lines,
    /// and the closing line.
    private struct EntryLayout {
        let opening: String
        let entryBlocks: [String]
        let closing: String

        /// Nil when a property's key does not start a line of its own, in the order the properties are read.
        init?(frontmatter: String, keys: [String]) {
            var lines: [String] = []
            (frontmatter as NSString).enumerateSubstrings(in: NSRange(location: 0, length: (frontmatter as NSString).length),
                                                          options: [.byLines, .substringNotRequired]) { _, _, enclosingRange, _ in
                lines.append((frontmatter as NSString).substring(with: enclosingRange))
            }
            guard lines.count >= 2 else { return nil }
            let closingIndex = lines.count - 1
            var starts: [Int] = []
            var searchFrom = 1
            for key in keys {
                guard let start = (searchFrom..<closingIndex).first(where: { index in
                    NoteFrontmatterEdit.writtenKeyLength(of: key, atStartOf: lines[index]) != nil
                }) else { return nil }
                starts.append(start)
                searchFrom = start + 1
            }
            guard let firstStart = starts.first else { return nil }
            opening = lines[0..<firstStart].joined()
            entryBlocks = starts.indices.map { position in
                let end = position + 1 < starts.count ? starts[position + 1] : closingIndex
                return lines[starts[position]..<end].joined()
            }
            closing = lines[closingIndex]
            // A last property whose line has no line break would join the closing line once moved up.
            // Scalars, not characters: Swift reads `\r\n` as one character, which `hasSuffix("\n")` does not match.
            guard entryBlocks.allSatisfy({ block in block.unicodeScalars.last == "\n" || block.unicodeScalars.last == "\r" }) else { return nil }
        }
    }

    /// The property and value that place a cover's picture at `verticalFocus` (0 its top, 1 its bottom): Banners'
    /// `banner_y` (0 to 1) when the note writes it, else Pixel Banner's `banner-y` (0 to 100), the plugin whose
    /// `banner: "[[picture]]"` Graphite writes.
    public static func coverPosition(_ verticalFocus: Double, in properties: [NoteProperty]) -> NoteProperty {
        let focus = min(max(verticalFocus, 0), 1)
        if properties.contains(where: { property in property.key == NoteBanner.bannersVerticalKey }) {
            return NoteProperty(key: NoteBanner.bannersVerticalKey, value: .number((focus * 100).rounded() / 100))
        }
        return NoteProperty(key: NoteBanner.pixelBannerVerticalKey, value: .number((focus * 100).rounded()))
    }
}
