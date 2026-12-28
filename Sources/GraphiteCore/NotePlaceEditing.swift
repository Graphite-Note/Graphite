/**
 * File: NotePlaceEditing.swift
 * ----------------------------
 * Layer: Core
 * Description: The places a map writes into a note: which of its place properties gets them, in which form (a list of
 *              numbers, two for each place, or text where the note writes one as text), and the edit of the note's text
 *              or a new note's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 28/12/2026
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

    /// The value `places` are written as over `existing`: none as an empty value, one as
    /// `value(for:replacing:declaredType:)` writes it, and several as a list of their numbers, latitude and longitude of
    /// one after the other. Obsidian's Maps plugin takes a list's first two items for the note's place, so it shows the
    /// first of these where it is; from a list of `"lat, lng"` texts it would take two latitudes.
    public static func value(for places: [BaseCoordinate], replacing existing: PropertyValue, declaredType: PropertyType?) -> PropertyValue {
        guard let firstPlace = places.first else {
            if case .list = existing { return .list([]) }
            return .empty
        }
        if places.count == 1 { return value(for: firstPlace, replacing: existing, declaredType: declaredType) }
        return .list(places.flatMap { place in [formatted(place.latitude), formatted(place.longitude)] })
    }

    /// Whether `value` reads as a place, or as several, as the maps read it.
    public static func isPlace(_ value: PropertyValue) -> Bool {
        !places(in: value).isEmpty
    }

    /// The first place `value` holds; nil for anything else.
    public static func coordinate(in value: PropertyValue) -> BaseCoordinate? { places(in: value).first }

    /// The places `value` holds, read as the maps read them (`BaseCoordinate.places(in:)`); none for anything else.
    public static func places(in value: PropertyValue) -> [BaseCoordinate] {
        switch value {
        case .text(let text): BaseCoordinate.places(in: .string(text))
        case .list(let items): BaseCoordinate.places(in: .list(items.map { item in BaseValue.string(item) }))
        case .empty, .number, .checkbox, .date, .dateTime, .unsupported: []
        }
    }

    /// Whether `value` holds places and nothing else, so writing its places anew loses nothing: not a third number or a
    /// name after a place.
    public static func holdsOnlyPlaces(_ value: PropertyValue) -> Bool {
        let places = places(in: value)
        guard case .list(let items) = value else { return !places.isEmpty }
        return !places.isEmpty && (items.count == places.count * 2 || items.count == places.count)
    }

    /// Whether `value` is places whatever its property is called. Two numbers can also be a score or a grid square, written
    /// one by one (`3`, `5`) or as one text (`"3, 5"`), so they count only when each has the three decimals or more a
    /// place on a map has.
    public static func isWrittenAsPlaces(_ value: PropertyValue) -> Bool {
        guard holdsOnlyPlaces(value) else { return false }
        switch value {
        case .text(let text): return hasDecimalsOfPlaces(text)
        case .list(let items): return items.allSatisfy(hasDecimalsOfPlaces)
        case .empty, .number, .checkbox, .date, .dateTime, .unsupported: return false
        }
    }

    /// Whether `value` can be picked on the map whatever its property is called: it reads as one place, or is written as
    /// places. In a list of other pairs, such as scores, the place chosen would replace every one of them.
    public static func canBePickedOnMap(_ value: PropertyValue) -> Bool {
        places(in: value).count == 1 || isWrittenAsPlaces(value)
    }

    /// Whether every number in `text`, one or a `"lat, lng"` pair, is written with three decimals or more.
    private static func hasDecimalsOfPlaces(_ text: String) -> Bool {
        text.split(separator: ",").allSatisfy { number in
            guard let point = number.firstIndex(of: ".") else { return false }
            return number[number.index(after: point)...].prefix { character in character.isNumber }.count >= 3
        }
    }

    /// `places` with the one at `placeIndex` moved to `place`; past the last one, `place` is added.
    public static func places(_ places: [BaseCoordinate], settingPlaceAt placeIndex: Int, to place: BaseCoordinate) -> [BaseCoordinate] {
        guard places.indices.contains(placeIndex) else { return places + [place] }
        var changedPlaces = places
        changedPlaces[placeIndex] = place
        return changedPlaces
    }

    /// Which of `places` a marker at `previousPlace` stands for: the nearest, as a place is written with fewer decimals
    /// than a drag gives; the first without a previous place.
    private static func placeIndex(of previousPlace: BaseCoordinate?, in places: [BaseCoordinate]) -> Int {
        guard let previousPlace else { return 0 }
        let distances = places.map { place in MapPlaceGrouping.distanceMeters(from: previousPlace, to: place) }
        return distances.indices.min { leftIndex, rightIndex in distances[leftIndex] < distances[rightIndex] } ?? 0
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
    /// in the form `value(for:replacing:declaredType:)` chooses. Of a note with several places only the one at
    /// `previousPlace` moves. Throws when the frontmatter is not YAML Graphite can
    /// rewrite without changing other properties; nil when the note already says so.
    public static func edit(setting coordinate: BaseCoordinate, movedFrom previousPlace: BaseCoordinate? = nil, in noteText: String,
                            placePropertyNames: [String], selection: NSRange, declaredTypes: [String: PropertyType] = [:]) throws -> MarkdownTextEdit? {
        let properties = writtenProperties(in: noteText, declaredTypes: declaredTypes)
        let name = propertyName(in: properties, placePropertyNames: placePropertyNames)
        let existing = properties.first { property in property.key == name }?.value
        let declaredType = declaredType(ofPropertyNamed: name, in: declaredTypes)
        let writtenPlaces = existing.map(places(in:)) ?? []
        let value = if let existing, writtenPlaces.count > 1 {
            value(for: places(writtenPlaces, settingPlaceAt: placeIndex(of: previousPlace, in: writtenPlaces), to: coordinate),
                  replacing: existing, declaredType: declaredType)
        } else {
            value(for: coordinate, replacing: existing, declaredType: declaredType)
        }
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
