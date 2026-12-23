/**
 * File: BasePropertyChoice.swift
 * ------------------------------
 * Layer: UI
 * Description: The properties a base's pickers offer, each with the name people read, its type's icon and the kind of
 *              value it holds, and the list a picker shows: recent first, then the notes', the file's and formulas.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// One property a picker offers.
struct BasePropertyChoice: Identifiable, Hashable {
    let property: BasePropertyIdentifier
    /// The column's name from the base, or the property's own name: never `note.` or `file.` spelling.
    let title: String
    let systemImage: String
    /// The type's name, shown beside the title ("Number", "Date").
    let typeTitle: String
    let kind: BaseFilterValueKind
    var id: BasePropertyIdentifier { property }

    enum Section: Int, CaseIterable, Comparable {
        case note, file, formula

        var title: String {
            switch self {
            case .note: "Properties"
            case .file: "File"
            case .formula: "Formulas"
            }
        }

        static func < (leftSection: Section, rightSection: Section) -> Bool { leftSection.rawValue < rightSection.rawValue }
    }

    var section: Section {
        switch property {
        case .note: .note
        case .file: .file
        case .formula: .formula
        }
    }
}

extension BasePropertyIdentifier {
    /// Equal for two spellings of one note property: a base finds a note's property whatever its capitals (`BaseFileRecord`).
    var ignoringCapitals: BasePropertyIdentifier {
        guard case .note(let name) = self else { return self }
        return .note(name.folding(options: .caseInsensitive, locale: nil))
    }
}

extension [BasePropertyChoice] {
    /// The choice of a property a base names, which it may write with other capitals than the notes.
    func choice(of property: BasePropertyIdentifier) -> BasePropertyChoice? {
        if let sameSpelling = first(where: { choice in choice.property == property }) { return sameSpelling }
        let sought = property.ignoringCapitals
        return first { choice in choice.property.ignoringCapitals == sought }
    }
}

/// Builds the choices of a base's pickers from what the base and the vault know.
enum BasePropertyCatalog {
    /// The file's properties a person filters, sorts or shows by, in Obsidian's order.
    static let fileProperties: [String] = ["name", "folder", "tags", "ctime", "mtime", "ext", "size", "path", "links", "backlinks"]

    /// `properties` with each note property once, whatever its capitals: spelled as in `ownSpellings`, the first there
    /// first, or as it comes first in the list.
    static func onePerProperty(_ properties: [BasePropertyIdentifier], spelledAs ownSpellings: [BasePropertyIdentifier]) -> [BasePropertyIdentifier] {
        let spellings = Dictionary(ownSpellings.map { property in (property.ignoringCapitals, property) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<BasePropertyIdentifier>()
        return properties.compactMap { property in
            let key = property.ignoringCapitals
            return seen.insert(key).inserted ? spellings[key] ?? property : nil
        }
    }

    /// - Parameters:
    ///   - noteNames: Note property names, from the vault and from the base's notes.
    ///   - declaredTypes: The vault's property types.
    ///   - definition: The base, for its formulas, its column names and the properties its views already show.
    static func choices(noteNames: [String], declaredTypes: [String: PropertyType], definition: BaseDefinition?) -> [BasePropertyChoice] {
        let sortedNames = noteNames.sorted { leftName, rightName in leftName.localizedStandardCompare(rightName) == .orderedAscending }
        let shownNoteProperties = definition?.views.flatMap(\.order).filter { property in if case .note = property { true } else { false } } ?? []
        let properties = onePerProperty(sortedNames.map(BasePropertyIdentifier.note) + shownNoteProperties
            + fileProperties.map(BasePropertyIdentifier.file)
            + (definition?.formulas.map { formula in BasePropertyIdentifier.formula(formula.name) } ?? []), spelledAs: shownNoteProperties)
        let foldedTypes = Dictionary(declaredTypes.map { name, type in (name.lowercased(), type) }, uniquingKeysWith: { firstType, _ in firstType })
        return properties.map { property in
            choice(for: property, declaredType: declaredTypes[property.name] ?? foldedTypes[property.name.lowercased()], definition: definition)
        }
    }

    static func choice(for property: BasePropertyIdentifier, declaredType: PropertyType?, definition: BaseDefinition?) -> BasePropertyChoice {
        let kind = BaseFilterValueKind.of(property, declaredType: declaredType)
        let title = definition?.displayName(for: property) ?? property.defaultDisplayName
        switch property {
        case .note:
            let type = declaredType ?? .text
            return BasePropertyChoice(property: property, title: title, systemImage: type.systemImage, typeTitle: type.title, kind: kind)
        case .file(let name):
            return BasePropertyChoice(property: property, title: title.prefix(1).uppercased() + title.dropFirst(), systemImage: fileSymbol(name),
                                      typeTitle: "File", kind: kind)
        case .formula:
            return BasePropertyChoice(property: property, title: title, systemImage: "function", typeTitle: "Formula", kind: kind)
        }
    }

    private static func fileSymbol(_ name: String) -> String {
        switch name {
        case "name", "basename": "doc"
        case "folder", "path": "folder"
        case "tags": "tag"
        case "ctime", "mtime": "calendar"
        case "size": "number"
        case "links", "embeds": "link"
        case "backlinks": "arrow.uturn.backward"
        default: "doc.badge.ellipsis"
        }
    }

    /// The choices a picker lists for `searchText`: names containing it, ignoring capitals and accents; with no search,
    /// the recent ones first, then each section in order.
    static func listed(_ choices: [BasePropertyChoice], searchText: String, recent: [BasePropertyIdentifier],
                       excluding excluded: Set<BasePropertyIdentifier> = []) -> BasePropertyListing {
        let excluded = Set(excluded.map(\.ignoringCapitals))
        let available = choices.filter { choice in !excluded.contains(choice.property.ignoringCapitals) }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? available : available.filter { choice in
            choice.title.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || choice.property.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let recentChoices = query.isEmpty ? recent.compactMap { property in available.choice(of: property) } : []
        let sections = BasePropertyChoice.Section.allCases.compactMap { section -> (BasePropertyChoice.Section, [BasePropertyChoice])? in
            let sectionChoices = matching.filter { choice in choice.section == section }
            return sectionChoices.isEmpty ? nil : (section, sectionChoices)
        }
        return BasePropertyListing(recent: recentChoices, sections: sections)
    }
}

/// What a property picker lists: the recent choices, then each section with its choices.
struct BasePropertyListing {
    let recent: [BasePropertyChoice]
    let sections: [(BasePropertyChoice.Section, [BasePropertyChoice])]
}
