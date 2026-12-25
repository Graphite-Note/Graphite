/**
 * File: PropertySetList.swift
 * ---------------------------
 * Layer: Core
 * Description: Property sets: named lists of properties, each with a type and a starting value, added to a note in one
 *              step, kept in `.obsidian/graphite-property-sets.json`.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation

/// A property of a set: what a note given the set gets it with.
public struct PropertySetProperty: Identifiable, Sendable {
    /// Tells the rows of an editor apart; not kept in the file and not part of what makes two properties equal.
    public let id = UUID()
    public var name: String
    /// The type a name new to the vault gets; one the vault has a type for keeps it.
    public var type: PropertyType
    /// The value as it is typed; empty adds the property with none.
    public var startingValue: String
    /// What another build wrote beside these, kept.
    fileprivate var otherFields: [String: JSONValue] = [:]

    public init(name: String, type: PropertyType = .text, startingValue: String = "") {
        self.name = name
        self.type = type
        self.startingValue = startingValue
    }
}

extension PropertySetProperty: Equatable {
    public static func == (leftProperty: Self, rightProperty: Self) -> Bool {
        leftProperty.name == rightProperty.name && leftProperty.type == rightProperty.type
            && leftProperty.startingValue == rightProperty.startingValue && leftProperty.otherFields == rightProperty.otherFields
    }
}

/// Properties used together all the time, such as a project's icon, `status` and `due`, under one name.
public struct PropertySet: Equatable, Sendable, Identifiable {
    public var name: String
    public var properties: [PropertySetProperty]
    fileprivate var otherFields: [String: JSONValue] = [:]

    public var id: String { name }

    public init(name: String, properties: [PropertySetProperty]) {
        self.name = name
        self.properties = properties
    }

    /// The set as it is kept: names without spaces around them, without the rows left unnamed and without a name's
    /// second row, as a note has a property once.
    public var tidied: PropertySet {
        var tidied = self
        tidied.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var keptNames: Set<String> = []
        tidied.properties = properties.compactMap { property in
            var kept = property
            kept.name = property.name.trimmingCharacters(in: .whitespacesAndNewlines)
            kept.startingValue = property.startingValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return !kept.name.isEmpty && keptNames.insert(kept.name.lowercased()).inserted ? kept : nil
        }
        return tidied
    }

    /// The properties a note with `writtenNames` does not have yet: those it has keep their values. Names are matched
    /// without regard to case, as Obsidian matches them.
    public func missingProperties(writtenNames: [String]) -> [PropertySetProperty] {
        let written = Set(writtenNames.map { name in name.lowercased() })
        return properties.filter { property in !written.contains(property.name.lowercased()) }
    }

    /// The set as an editor that opened it as `opened` leaves it, with what was written to the file meanwhile, in another
    /// window or on another device: a row left alone here is as `written` has it, or gone with it, and a row added there comes
    /// last. A row changed on both sides is as it is here. Rows are known by their identifiers, so a renamed one is itself.
    func keepingChanges(of written: PropertySet, since opened: PropertySet) -> PropertySet {
        guard written != opened else { return self }
        func row(called name: String, in set: PropertySet) -> PropertySetProperty? {
            set.properties.first { property in property.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        var kept = self
        kept.otherFields = written.otherFields
        kept.properties = properties.compactMap { property in
            guard property == opened.properties.first(where: { former in former.id == property.id }) else { return property }
            return row(called: property.name, in: written)
        }
        kept.properties += written.properties.filter { property in
            row(called: property.name, in: opened) == nil && row(called: property.name, in: kept) == nil
        }
        return kept
    }
}

public enum PropertySetListError: Error, Equatable {
    case notAJSONObject
    case setsNotAList
    /// Another set has the name, one the editor did not know of yet: made in another window or on another device.
    case nameTaken
}

/// Graphite's optional `.obsidian/graphite-property-sets.json`, `{"sets": [{"name", "properties": [{"name", "type",
/// "value"}]}]}`, in the order they were made. Entries and keys this build does not understand are kept as they were.
public struct PropertySetList: Equatable, Sendable {
    public static let configurationPath = ".obsidian/graphite-property-sets.json"
    private enum FieldName {
        static let sets = "sets", name = "name", properties = "properties", type = "type", value = "value"
    }
    private enum Entry: Equatable {
        case set(PropertySet)
        case unreadable(JSONValue)
    }

    private var entries: [Entry] = []
    private var otherFields: [String: JSONValue] = [:]

    public init() {}

    /// Reads the file's data; nothing means no sets. Throws for a file that is not this format, so it is never overwritten.
    public init(configurationData: Data?) throws {
        guard let configurationData, !configurationData.isEmpty else { return }
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: configurationData) // Not JSON is refused below.
        guard case .object(var object) = decoded else { throw PropertySetListError.notAJSONObject }
        switch object.removeValue(forKey: FieldName.sets) {
        case .array(let values): entries = values.map { value in Self.set(from: value).map(Entry.set) ?? .unreadable(value) }
        case nil, .null: break
        default: throw PropertySetListError.setsNotAList
        }
        otherFields = object
    }

    public var sets: [PropertySet] {
        entries.compactMap { entry in if case .set(let set) = entry { set } else { nil } }
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// Puts `set` where the one called `replacedName` is, or last when there is none of that name. A set is known by its
    /// name alone, so the name of another one is refused: of two, only the first could be changed or deleted.
    /// - Parameter opened: The set as the editor opened it, so that what came into the file since stays.
    public mutating func save(_ set: PropertySet, replacing replacedName: String?, openedAs opened: PropertySet? = nil) throws {
        let position = replacedName.flatMap(position(of:))
        let isRenamedOrNew = position == nil || set.name != replacedName
        if isRenamedOrNew, entries.indices.contains(where: { index in index != position && isSet(at: index, named: set.name) }) {
            throw PropertySetListError.nameTaken
        }
        guard let position else { return entries.append(.set(set)) }
        if let opened, case .set(let written) = entries[position] {
            entries[position] = .set(set.keepingChanges(of: written, since: opened))
        } else {
            entries[position] = .set(set)
        }
    }

    private func isSet(at index: Int, named name: String) -> Bool {
        if case .set(let set) = entries[index] { set.name.caseInsensitiveCompare(name) == .orderedSame } else { false }
    }

    public mutating func remove(named name: String) {
        if let position = position(of: name) { entries.remove(at: position) }
    }

    private func position(of name: String) -> Int? {
        entries.firstIndex { entry in if case .set(let set) = entry { set.name == name } else { false } }
    }

    public func configurationData() throws -> Data {
        var object = otherFields
        object[FieldName.sets] = .array(entries.map { entry in
            switch entry {
            case .set(let set): Self.value(of: set)
            case .unreadable(let value): value
            }
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(JSONValue.object(object))
    }

    private static func set(from value: JSONValue) -> PropertySet? {
        guard case .object(var fields) = value, case .string(let name)? = fields.removeValue(forKey: FieldName.name),
              case .array(let values)? = fields.removeValue(forKey: FieldName.properties) else { return nil }
        let properties = values.compactMap(property(from:))
        // A property this build cannot read would be lost by the next save, so the whole set is left as it is.
        guard properties.count == values.count else { return nil }
        var set = PropertySet(name: name, properties: properties)
        set.otherFields = fields
        return set
    }

    private static func property(from value: JSONValue) -> PropertySetProperty? {
        guard case .object(var fields) = value, case .string(let name)? = fields.removeValue(forKey: FieldName.name) else { return nil }
        var property = PropertySetProperty(name: name)
        if let typeValue = fields.removeValue(forKey: FieldName.type) {
            guard case .string(let typeName) = typeValue, let type = PropertyType(rawValue: typeName) else { return nil }
            property.type = type
        }
        if let startingValue = fields.removeValue(forKey: FieldName.value) {
            guard case .string(let text) = startingValue else { return nil }
            property.startingValue = text
        }
        property.otherFields = fields
        return property
    }

    private static func value(of set: PropertySet) -> JSONValue {
        var fields = set.otherFields
        fields[FieldName.name] = .string(set.name)
        fields[FieldName.properties] = .array(set.properties.map { property in
            var propertyFields = property.otherFields
            propertyFields[FieldName.name] = .string(property.name)
            propertyFields[FieldName.type] = .string(property.type.rawValue)
            if !property.startingValue.isEmpty { propertyFields[FieldName.value] = .string(property.startingValue) }
            return .object(propertyFields)
        })
        return .object(fields)
    }
}

extension VaultStore {
    /// Graphite's property sets (`.obsidian/graphite-property-sets.json`); none when missing.
    public nonisolated func propertySets() async throws -> PropertySetList {
        try await readSettingsFile(at: PropertySetList.configurationPath, as: PropertySetList.init(configurationData:))
    }

    /// Changes the property sets as they are in the file now, keeping what other devices and builds wrote.
    @discardableResult
    public func updatePropertySets(_ change: @Sendable (inout PropertySetList) throws -> Void) throws -> PropertySetList {
        var updated = PropertySetList()
        try saveConfiguration(at: PropertySetList.configurationPath) { existingData in
            updated = try PropertySetList(configurationData: existingData)
            try change(&updated)
            return try updated.configurationData()
        }
        return updated
    }
}
