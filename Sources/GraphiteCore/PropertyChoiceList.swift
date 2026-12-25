/**
 * File: PropertyChoiceList.swift
 * ------------------------------
 * Layer: Core
 * Description: Graphite's choices for properties shown as a Select or a Status, with a colour for each value (one of
 *              Notion's nine or any `#rrggbb`), kept in `.obsidian/graphite-property-choices.json`. Notes keep the
 *              chosen value as plain text, which Obsidian reads as any text property; Obsidian ignores the file.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation

/// A choice's colour, named as Notion names its Select colours. A name this build does not know is kept as written.
public enum PropertyChoiceColor: Hashable, Sendable {
    case gray, brown, orange, yellow, green, blue, purple, pink, red
    /// Any colour, picked with the system's colour picker, written as `#rrggbb`. A build that knows only the names keeps
    /// it as written (`unknown`) and draws the chip gray.
    case custom(hex: String)
    case unknown(String)

    /// The colours offered, in Notion's order.
    public static let offered: [PropertyChoiceColor] = [.gray, .brown, .orange, .yellow, .green, .blue, .purple, .pink, .red]

    public init(name: String) {
        if let offeredColor = Self.offered.first(where: { color in color.name == name }) {
            self = offeredColor
        } else if name.hasPrefix("#"), let canonicalHex = TextColorMarkup.canonicalHex(name), canonicalHex.count == 7 {
            self = .custom(hex: canonicalHex)
        } else {
            self = .unknown(name)
        }
    }

    /// The name written in the file.
    public var name: String {
        switch self {
        case .gray: "gray"
        case .brown: "brown"
        case .orange: "orange"
        case .yellow: "yellow"
        case .green: "green"
        case .blue: "blue"
        case .purple: "purple"
        case .pink: "pink"
        case .red: "red"
        case .custom(let hex): hex
        case .unknown(let name): name
        }
    }

    /// The colour given to the choice at `position` of a new list, so neighbouring choices differ.
    public static func suggested(forPosition position: Int) -> PropertyChoiceColor {
        let cycle: [PropertyChoiceColor] = [.blue, .green, .orange, .purple, .pink, .yellow, .red, .brown, .gray]
        return cycle[position % cycle.count]
    }
}

/// How a property's choices are shown: Notion's Select (any one value) or Status (a value along a way to done).
public enum PropertyChoiceStyle: Hashable, Sendable {
    case select, status
    case unknown(String)

    public init(name: String) {
        switch name {
        case "select": self = .select
        case "status": self = .status
        default: self = .unknown(name)
        }
    }

    public var name: String {
        switch self {
        case .select: "select"
        case .status: "status"
        case .unknown(let name): name
        }
    }

    /// The choices a new Status starts with, as Notion's do.
    public static let statusStartingChoices = [
        PropertyChoice(value: "Not started", color: .gray), PropertyChoice(value: "In progress", color: .blue), PropertyChoice(value: "Done", color: .green),
    ]
}

/// One value a property can be given, and its colour.
public struct PropertyChoice: Hashable, Sendable {
    public var value: String
    public var color: PropertyChoiceColor
    /// Fields this build does not write, kept as they were.
    var otherFields: [String: JSONValue] = [:]

    public init(value: String, color: PropertyChoiceColor) {
        self.value = value
        self.color = color
    }
}

/// The choices of one property.
public struct PropertyChoiceSet: Hashable, Sendable {
    public var style: PropertyChoiceStyle
    public var choices: [PropertyChoice]
    /// Fields this build does not write, kept as they were.
    var otherFields: [String: JSONValue] = [:]

    public init(style: PropertyChoiceStyle, choices: [PropertyChoice]) {
        self.style = style
        self.choices = choices
    }

    /// The choice written as `value`, matched without regard to case as Obsidian matches values.
    public func choice(for value: String) -> PropertyChoice? {
        choices.first { choice in choice.value.caseInsensitiveCompare(value) == .orderedSame }
    }

    /// The set with `value` added at its end in the next colour, unless it is there already or empty.
    public func adding(_ value: String) -> PropertyChoiceSet {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, choice(for: trimmed) == nil else { return self }
        var updated = self
        updated.choices.append(PropertyChoice(value: trimmed, color: .suggested(forPosition: choices.count)))
        return updated
    }

    /// The set with the choice written as `value` in `color`; unchanged when it has no such choice any more.
    public func recoloring(_ value: String, to color: PropertyChoiceColor) -> PropertyChoiceSet {
        var updated = self
        guard let position = choices.firstIndex(where: { choice in choice.value == value }) else { return self }
        updated.choices[position].color = color
        return updated
    }

    /// The set without the choice written as `value`.
    public func removing(_ value: String) -> PropertyChoiceSet {
        var updated = self
        updated.choices.removeAll { choice in choice.value == value }
        return updated
    }

    /// The choices a property is given when it becomes a Select or Status: nil when `existing` already has that style,
    /// so nothing is written; an existing set keeps its choices and colours, takes the style and gains the values it
    /// lacks; without one, a new set starts from the values (`starting`).
    public static func becoming(_ style: PropertyChoiceStyle, existing: PropertyChoiceSet?, withValues values: [String]) -> PropertyChoiceSet? {
        guard let existing else { return starting(style: style, withValues: values) }
        guard existing.style != style else { return nil }
        var restyled = values.reduce(existing) { set, value in set.adding(value) }
        restyled.style = style
        return restyled
    }

    /// A Select or Status for a property whose notes already use `values`, each a choice in its own colour; a Status
    /// with no values starts with Not started, In progress and Done.
    public static func starting(style: PropertyChoiceStyle, withValues values: [String]) -> PropertyChoiceSet {
        if values.isEmpty, style == .status { return PropertyChoiceSet(style: style, choices: PropertyChoiceStyle.statusStartingChoices) }
        return values.reduce(PropertyChoiceSet(style: style, choices: [])) { set, value in set.adding(value) }
    }
}

/// Why the choices file is refused rather than read; the file is then left as it is, never overwritten.
public enum PropertyChoiceListError: Error, LocalizedError, Equatable {
    case notAJSONObject
    case propertiesNotAnObject

    public var errorDescription: String? {
        "“\(PropertyChoiceList.configurationPath)” does not hold choices Graphite can read, so it was left as it is."
    }
}

/// Graphite's optional `.obsidian/graphite-property-choices.json`: for each property shown as a Select or a Status, its
/// choices and their colours, by property name. Entries and keys this build does not understand are kept as they were.
public struct PropertyChoiceList: Equatable, Sendable {
    public static let configurationPath = ".obsidian/graphite-property-choices.json"
    private enum FieldName {
        static let properties = "properties", style = "style", choices = "choices", value = "value", color = "color"
    }

    /// The sets by property name as written.
    public private(set) var setsByKey: [String: PropertyChoiceSet] = [:]
    private var unreadableEntries: [String: JSONValue] = [:]
    private var otherFields: [String: JSONValue] = [:]

    public init() {}

    /// Reads the file's data; nothing means no choices. Throws for a file that is not this format, so it is never
    /// overwritten.
    public init(configurationData: Data?) throws {
        guard let configurationData, !configurationData.isEmpty else { return }
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: configurationData) // Not JSON is refused below.
        guard case .object(var object) = decoded else { throw PropertyChoiceListError.notAJSONObject }
        switch object.removeValue(forKey: FieldName.properties) {
        case .object(let properties):
            for (key, entry) in properties {
                if case .object(let fields) = entry, let set = Self.choiceSet(from: fields) { setsByKey[key] = set } else { unreadableEntries[key] = entry }
            }
        case nil, .null: break
        default: throw PropertyChoiceListError.propertiesNotAnObject
        }
        otherFields = object
    }

    public var isEmpty: Bool { setsByKey.isEmpty && unreadableEntries.isEmpty }

    /// The choices of the property `key`, matched without regard to case as Obsidian matches names.
    public func choices(forKey key: String) -> PropertyChoiceSet? {
        setsByKey[key] ?? setsByKey.first { entry in entry.key.caseInsensitiveCompare(key) == .orderedSame }?.value
    }

    /// Gives the property `key` these choices, or none: it is then plain text again.
    public mutating func setChoices(_ set: PropertyChoiceSet?, forKey key: String) {
        let writtenKey = setsByKey.keys.first { existing in existing.caseInsensitiveCompare(key) == .orderedSame } ?? key
        guard var set else { setsByKey[writtenKey] = nil; return }
        set.otherFields = setsByKey[writtenKey]?.otherFields ?? set.otherFields
        setsByKey[writtenKey] = set
    }

    /// Gives `newKey` the choices of `oldKey`, keeping them under `oldKey` too: a property renamed in one note is still
    /// written under its old name in the vault's other notes. False, changing nothing, when the names differ only in
    /// case (Obsidian takes them for one property), when `oldKey` has no choices, or when `newKey` has its own.
    @discardableResult
    public mutating func copyChoices(from oldKey: String, to newKey: String) -> Bool {
        guard oldKey.caseInsensitiveCompare(newKey) != .orderedSame, let set = choices(forKey: oldKey), choices(forKey: newKey) == nil else { return false }
        setChoices(set, forKey: newKey)
        return true
    }

    /// Keeps a renamed property's choices under its new name.
    public mutating func renameKey(from oldKey: String, to newKey: String) {
        guard let writtenKey = setsByKey.keys.first(where: { existing in existing.caseInsensitiveCompare(oldKey) == .orderedSame }),
              let set = setsByKey.removeValue(forKey: writtenKey) else { return }
        setsByKey[newKey] = set
    }

    public func configurationData() throws -> Data {
        var properties = unreadableEntries
        for (key, set) in setsByKey { properties[key] = .object(Self.fields(of: set)) }
        var object = otherFields
        object[FieldName.properties] = .object(properties)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(JSONValue.object(object))
    }

    private static func choiceSet(from fields: [String: JSONValue]) -> PropertyChoiceSet? {
        guard case .string(let styleName)? = fields[FieldName.style], case .array(let entries)? = fields[FieldName.choices] else { return nil }
        var choices: [PropertyChoice] = []
        for entry in entries {
            guard case .object(let choiceFields) = entry, case .string(let value)? = choiceFields[FieldName.value] else { return nil }
            let colorName: String = if case .string(let name)? = choiceFields[FieldName.color] { name } else { PropertyChoiceColor.gray.name }
            var choice = PropertyChoice(value: value, color: PropertyChoiceColor(name: colorName))
            choice.otherFields = choiceFields.filter { field in field.key != FieldName.value && field.key != FieldName.color }
            choices.append(choice)
        }
        var set = PropertyChoiceSet(style: PropertyChoiceStyle(name: styleName), choices: choices)
        set.otherFields = fields.filter { field in field.key != FieldName.style && field.key != FieldName.choices }
        return set
    }

    private static func fields(of set: PropertyChoiceSet) -> [String: JSONValue] {
        var fields = set.otherFields
        fields[FieldName.style] = .string(set.style.name)
        fields[FieldName.choices] = .array(set.choices.map { choice -> JSONValue in
            var choiceFields = choice.otherFields
            choiceFields[FieldName.value] = .string(choice.value)
            choiceFields[FieldName.color] = .string(choice.color.name)
            return .object(choiceFields)
        })
        return fields
    }
}

extension VaultStore {
    /// Graphite's property choices (`.obsidian/graphite-property-choices.json`); none when missing.
    public nonisolated func propertyChoices() async throws -> PropertyChoiceList {
        try await readSettingsFile(at: PropertyChoiceList.configurationPath, as: PropertyChoiceList.init(configurationData:))
    }

    /// Changes the property choices, keeping what other builds wrote. A vault gets the file only once it has choices to
    /// keep; an unchanged list leaves the file as it was.
    @discardableResult
    public func updatePropertyChoices(_ change: @Sendable (inout PropertyChoiceList) -> Void) throws -> PropertyChoiceList {
        var updated = PropertyChoiceList()
        if try configurationData(at: PropertyChoiceList.configurationPath) == nil {
            change(&updated)
            if updated.isEmpty { return updated }
            updated = PropertyChoiceList()
        }
        try saveConfiguration(at: PropertyChoiceList.configurationPath) { existingData in
            let existing = try PropertyChoiceList(configurationData: existingData)
            updated = existing
            change(&updated)
            if updated == existing, let existingData { return existingData }
            return try updated.configurationData()
        }
        return updated
    }
}
