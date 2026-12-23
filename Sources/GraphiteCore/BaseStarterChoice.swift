/**
 * File: BaseStarterChoice.swift
 * -----------------------------
 * Layer: Core
 * Description: What a new base shows, chosen before anything else (the notes in a folder, with a tag, with a
 *              property, or every note), the filter that choice writes, and the columns of its first table.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// The first choice a new base asks for, in the words a person uses.
public enum BaseStarterChoice: Hashable, Sendable {
    /// The notes in a folder and its subfolders, as a vault path.
    case folder(String)
    /// The notes with a tag (nested tags included), without `#`.
    case tag(String)
    /// The notes that have a property, whatever its value.
    case property(String)
    case everyNote

    /// The base's filter for every view, as Obsidian's filter builder writes it.
    public var filter: BaseFilter {
        let isNote = BaseFilterCondition.quoted("md")
        switch self {
        case .folder(let folder):
            let inFolder = BaseFilterCondition(property: .file("folder"), filterOperator: .isInFolder, value: .text(folder))
            return .and([.expression(inFolder.expressionText), .expression("file.ext == " + isNote)])
        case .tag(let tag):
            let hasTag = BaseFilterCondition(property: .file("tags"), filterOperator: .hasTag, value: .text(Self.tagName(tag)))
            return .and([.expression(hasTag.expressionText)])
        case .property(let name):
            return .and([.expression(BaseFilterCondition(property: .note(name), filterOperator: .hasProperty).expressionText)])
        case .everyNote:
            return .and([.expression("file.ext == " + isNote)])
        }
    }

    /// A property the first table shows even when few notes have it: the one the base was made for.
    var chosenProperty: String? {
        if case .property(let name) = self { return name }
        return nil
    }

    private static func tagName(_ tag: String) -> String {
        tag.hasPrefix("#") ? String(tag.dropFirst()) : tag
    }

    // MARK: A new base

    /// Whether a base is still what a new base starts as: one table of every file, with no filter, column, sort, group,
    /// limit or formula. Obsidian and Graphite both write such a base when one is made.
    public static func isUnconfigured(_ definition: BaseDefinition) -> Bool {
        guard definition.filters == nil, !definition.hasUnreadableFilters, definition.formulas.isEmpty, definition.views.count == 1,
              let view = definition.views.first else { return false }
        return view.type == .table && view.filters == nil && !view.hasUnreadableFilters && view.order.isEmpty && view.sort.isEmpty
            && view.groupBy == nil && view.limit == nil
    }

    // MARK: The first table

    /// The most columns besides the name a first table shows; more fit a phone's width badly.
    public static let maximumPropertyColumnCount = 4

    /// Properties that set how a note looks or is published rather than what it is about.
    private static let presentationPropertyNames: Set<String> = [
        "position", "cssclasses", "cssclass", "aliases", "alias", "banner", "banner_y", "banner-y", "cover", "icon", "publish", "permalink",
    ]

    /// The columns of the first table: the file's name, then the note properties at least half the notes share, most
    /// shared first (the chosen property first of all), at most `maximumPropertyColumnCount`.
    public func firstColumns(records: [BaseFileRecord]) -> [BasePropertyIdentifier] {
        // Notes write one property in different capitals (`Rating`, `rating`), which is one column: written as in the
        // first note that has it.
        struct NoteShare {
            let firstSeen: Int
            let writtenName: String
            var noteCount = 0
        }
        var shares: [String: NoteShare] = [:]
        for record in records {
            var namesOfRecord = Set<String>()
            // In the note's own order, so properties every note shares keep the order the notes write them in.
            for key in record.properties.map(\.key) {
                let name = key.lowercased()
                guard !Self.presentationPropertyNames.contains(name), namesOfRecord.insert(name).inserted else { continue }
                let newShare = NoteShare(firstSeen: shares.count, writtenName: key)
                shares[name, default: newShare].noteCount += 1
            }
        }
        let threshold = max(1, (records.count + 1) / 2)
        let sharesByCount = shares.filter { name, share in share.noteCount >= threshold && name != chosenProperty?.lowercased() }.values.sorted { left, right in
            left.noteCount != right.noteCount ? left.noteCount > right.noteCount : left.firstSeen < right.firstSeen
        }
        let names = [chosenProperty].compactMap { name in name } + sharesByCount.map(\.writtenName)
        return [.file("name")] + names.prefix(Self.maximumPropertyColumnCount).map(BasePropertyIdentifier.note)
    }
}
