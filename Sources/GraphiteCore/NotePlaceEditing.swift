/**
 * File: NotePlaceEditing.swift
 * ----------------------------
 * Layer: Core
 * Description: The place a map writes into a note: which of its place properties gets it, in which form (a list of two
 *              numbers, or text where the note writes text), and the edit of the note's text or a new note's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import Foundation

public enum NotePlaceEditing {
    /// Six decimals of a degree, about 0.1 m: finer than a finger or a pointer can place a pin.
    static let decimalPlaces = 6

    /// A degree as a place property writes it: six decimals at most, without trailing zeros, with a point whatever the
    /// region's number format, so Obsidian and its map plugins read it back.
    public static func formatted(_ degrees: Double) -> String {
        var text = String(format: "%.\(decimalPlaces)f", locale: Locale(identifier: "en_US_POSIX"), degrees)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    /// The place as one line of text, `48.8584, 2.2945`, as shown under a map and written in a text property.
    public static func text(of coordinate: BaseCoordinate) -> String {
        formatted(coordinate.latitude) + ", " + formatted(coordinate.longitude)
    }

    /// The value `coordinate` is written as over `existing`: text where the note already writes its place as text, or
    /// where the property is empty and the vault types it as text; otherwise a list of two numbers, the form Obsidian's
    /// Maps plugin documents.
    public static func value(for coordinate: BaseCoordinate, replacing existing: PropertyValue?, declaredType: PropertyType?) -> PropertyValue {
        let writesText: Bool
        switch existing {
        case .text?: writesText = true
        case .empty?, nil: writesText = declaredType == .text
        case .list?, .number?, .checkbox?, .date?, .dateTime?, .unsupported?: writesText = false
        }
        if writesText { return .text(text(of: coordinate)) }
        return .list([formatted(coordinate.latitude), formatted(coordinate.longitude)])
    }

    /// Whether `value` reads as a place, as the maps read it.
    public static func isPlace(_ value: PropertyValue) -> Bool {
        coordinate(in: value) != nil
    }

    /// The place `value` holds, read as the maps read it (`BaseCoordinate(value:)`); nil for anything else.
    public static func coordinate(in value: PropertyValue) -> BaseCoordinate? {
        switch value {
        case .text(let text): BaseCoordinate(value: .string(text))
        case .list(let items): BaseCoordinate(value: .list(items.map { item in BaseValue.string(item) }))
        case .empty, .number, .checkbox, .date, .dateTime, .unsupported: nil
        }
    }

    /// The property a place from the map goes into: the first of `placePropertyNames` the note writes a place in, else
    /// the first of them the note has at all (an empty `coordinates:`), else the first of them.
    public static func propertyName(in properties: [NoteProperty], placePropertyNames: [String]) -> String {
        func written(_ name: String) -> NoteProperty? {
            properties.first { property in property.key.caseInsensitiveCompare(name) == .orderedSame }
        }
        if let placed = placePropertyNames.lazy.compactMap(written).first(where: { property in isPlace(property.value) }) { return placed.key }
        if let present = placePropertyNames.lazy.compactMap(written).first { return present.key }
        return placePropertyNames.first ?? PlacedNote.defaultPropertyNames[0]
    }

    /// The edit of `noteText` that writes `coordinate` into its place property (`propertyName(in:placePropertyNames:)`),
    /// in the form `value(for:replacing:declaredType:)` chooses. Throws when the frontmatter is not YAML Graphite can
    /// rewrite without changing other properties; nil when the note already says so.
    public static func edit(setting coordinate: BaseCoordinate, in noteText: String, placePropertyNames: [String], selection: NSRange,
                            declaredTypes: [String: PropertyType] = [:]) throws -> MarkdownTextEdit? {
        let properties = writtenProperties(in: noteText, declaredTypes: declaredTypes)
        let name = propertyName(in: properties, placePropertyNames: placePropertyNames)
        let existing = properties.first { property in property.key == name }?.value
        let value = value(for: coordinate, replacing: existing, declaredType: declaredType(ofPropertyNamed: name, in: declaredTypes))
        return try NoteFrontmatterEdit.settingProperty(name, to: value, in: noteText, selection: selection, declaredTypes: declaredTypes)
    }

    /// The text of a new note placed at `coordinate`: only its frontmatter, with the place in the first of the vault's
    /// place properties.
    public static func newNoteText(placedAt coordinate: BaseCoordinate, placePropertyNames: [String], declaredTypes: [String: PropertyType] = [:]) -> String {
        let name = propertyName(in: [], placePropertyNames: placePropertyNames)
        let placeValue = value(for: coordinate, replacing: nil, declaredType: declaredType(ofPropertyNamed: name, in: declaredTypes))
        return NoteProperties.replacingFrontmatter(in: "", with: [NoteProperty(key: name, value: placeValue)])
    }

    /// The type the vault gives a property, whose name `.obsidian/types.json` may write in another case.
    private static func declaredType(ofPropertyNamed name: String, in declaredTypes: [String: PropertyType]) -> PropertyType? {
        declaredTypes[name] ?? declaredTypes.first { entry in entry.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private static func writtenProperties(in noteText: String, declaredTypes: [String: PropertyType]) -> [NoteProperty] {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0,
              let yaml = try? MarkdownSemantics.parse(source.substring(to: frontmatterLength)).frontmatter, // Unparsable: no properties.
              let properties = NoteProperties.parse(yaml, declaredTypes: declaredTypes) else { return [] }
        return properties
    }
}
