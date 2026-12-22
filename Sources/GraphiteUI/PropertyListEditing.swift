/**
 * File: PropertyListEditing.swift
 * -------------------------------
 * Layer: UI
 * Description: The property list the Properties panel's edits build on (each edit commits the whole list, kept until the
 *              note is parsed again), and the text entry and suggestion helpers its fields share.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.2
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a name or value field's suggestions are found for.
struct PropertyFieldQuery: Equatable {
    let text: String
    let isFocused: Bool
}

extension View {
    /// The suggestions under a value's field, as a list that takes the panel's width below the value.
    func suggestingValues(state: PropertySuggestionState, query: String,
                                      choose: @escaping (PropertySuggestions.Suggestion) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            self
            PropertySuggestionList(state: state, query: query, choose: choose)
        }
    }
}

/// The property list the panel's edits build on. Each edit commits the whole list, and
/// the reading view parses the note again only after a short delay. Until the parsed list
/// arrives, the panel keeps the list it last committed, so a second quick edit builds on
/// the first instead of reverting it.
struct PropertyListEditing: Equatable {
    private(set) var committedProperties: [NoteProperty]?
    /// The list last parsed since the panel shows; nil until it changes. A row that goes writes what is typed in it with
    /// the list it was drawn with, which can still hold a property removed since (seen in a small SwiftUI program).
    private var latestParsedProperties: [NoteProperty]?

    func properties(parsedProperties: [NoteProperty]) -> [NoteProperty] {
        committedProperties ?? parsedProperties
    }

    /// The note was parsed again, so its properties include every committed edit, or an
    /// edit made in another app that must not be overwritten with an older list.
    mutating func parsedPropertiesChanged(to parsedProperties: [NoteProperty]) {
        committedProperties = nil
        latestParsedProperties = parsedProperties
    }

    mutating func replacing(_ key: String, with value: PropertyValue, parsedProperties: [NoteProperty]) -> [NoteProperty] {
        let latestProperties = properties(parsedProperties: latestParsedProperties ?? parsedProperties)
        return record(latestProperties.map { existing in existing.key == key ? NoteProperty(key: key, value: value) : existing })
    }

    /// Nil when the name is empty, unchanged, or another property's. The renamed property goes last, as a new key is
    /// written; `MarkdownSession.renameProperty` keeps its place where it can.
    mutating func renaming(_ key: String, to newName: String, parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentProperties = properties(parsedProperties: parsedProperties)
        guard !trimmedName.isEmpty, trimmedName != key,
              let renamed = currentProperties.first(where: { existing in existing.key == key }),
              !currentProperties.contains(where: { existing in existing.key != key && existing.key.caseInsensitiveCompare(trimmedName) == .orderedSame })
        else { return nil }
        return record(currentProperties.filter { existing in existing.key != key } + [NoteProperty(key: trimmedName, value: renamed.value)])
    }

    /// Nil when the property is not there or already at `position` (0 is the first). The note moves the property's
    /// lines whole (`NoteFrontmatterArrangement`), as the list is the note's own in another order.
    mutating func moving(_ key: String, toPosition position: Int, parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        var currentProperties = properties(parsedProperties: parsedProperties)
        guard let fromIndex = currentProperties.firstIndex(where: { existing in existing.key == key }) else { return nil }
        let toIndex = min(max(position, 0), currentProperties.count - 1)
        guard fromIndex != toIndex else { return nil }
        currentProperties.insert(currentProperties.remove(at: fromIndex), at: toIndex)
        return record(currentProperties)
    }

    /// The properties shown just above and below `key`, the places Move Up and Move Down take it to; nil at either end.
    static func shownNeighbours(of key: String, in shownKeys: [String]) -> (above: String?, below: String?) {
        guard let position = shownKeys.firstIndex(of: key) else { return (nil, nil) }
        return (position > 0 ? shownKeys[position - 1] : nil, position + 1 < shownKeys.count ? shownKeys[position + 1] : nil)
    }

    mutating func removing(_ key: String, parsedProperties: [NoteProperty]) -> [NoteProperty] {
        record(properties(parsedProperties: parsedProperties).filter { existing in existing.key != key })
    }

    /// Nil when the name is empty or already used, which changes nothing.
    mutating func adding(_ name: String, value: PropertyValue = .empty, parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentProperties = properties(parsedProperties: parsedProperties)
        // Obsidian takes `Tags` and `tags` for one property, so a name differing only in case is taken.
        guard !trimmedName.isEmpty,
              !currentProperties.contains(where: { existing in existing.key.caseInsensitiveCompare(trimmedName) == .orderedSame }) else { return nil }
        return record(currentProperties + [NoteProperty(key: trimmedName, value: value)])
    }

    /// Adds several properties in one edit, as a property set does; nil when the note has them all.
    mutating func adding(_ added: [NoteProperty], parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        let currentProperties = properties(parsedProperties: parsedProperties)
        let missing = added.filter { property in
            !currentProperties.contains { existing in existing.key.caseInsensitiveCompare(property.key) == .orderedSame }
        }
        return missing.isEmpty ? nil : record(currentProperties + missing)
    }

    private mutating func record(_ updatedProperties: [NoteProperty]) -> [NoteProperty] {
        committedProperties = updatedProperties
        return updatedProperties
    }
}

/// Whether a property's text needs a field of several lines, which keeps its line breaks.
enum PropertyFieldLines {
    /// The line break a YAML block ends with is no second line.
    static func holdsSeveral(_ text: String) -> Bool {
        text.trimmingCharacters(in: .newlines).contains(where: \.isNewline)
    }
}

extension View {
    /// Text that is written into a note's Markdown or YAML, or names a file: what is typed
    /// is kept as typed. Autocorrection on the iPad also turns `--` and `---` into dashes
    /// and straight quotes into curly ones, which changed property values, YAML and names.
    func literalTextEntry() -> some View {
        #if canImport(UIKit)
        autocorrectionDisabled().textInputAutocapitalization(.never)
        #else
        autocorrectionDisabled()
        #endif
    }
}
