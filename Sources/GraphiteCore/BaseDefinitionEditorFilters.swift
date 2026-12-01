/**
 * File: BaseDefinitionEditorFilters.swift
 * ---------------------------------------
 * Layer: Core
 * Description: Edits a .base file's filters (for every view or for one), its column display names and a view's
 *              summaries, writing them as Obsidian writes them and leaving the rest of the file as written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import Yams

extension BaseDefinitionEditor {
    /// Which filters an edit replaces: the base's own `filters`, which every view applies, or one view's.
    public enum FilterScope: Hashable, Sendable {
        case everyView
        /// The view's position in the file's `views` list (`BaseView.id`).
        case view(Int)
    }

    /// Replaces the filters of `scope` with `filter`, written as `and:`, `or:` and `not:` lists of expressions as
    /// Obsidian writes them, or removes them for nil.
    public mutating func setFilter(_ filter: BaseFilter?, scope: FilterScope) throws {
        let filterNode = filter.map(Self.filterNode)
        switch scope {
        case .everyView:
            rootMapping["filters"] = filterNode
        case .view(let viewIndex):
            try updateView(at: viewIndex) { viewMapping in viewMapping["filters"] = filterNode }
        }
    }

    static func filterNode(_ filter: BaseFilter) -> Node {
        func group(_ key: String, _ children: [BaseFilter]) -> Node {
            var mapping = Node.Mapping([])
            mapping[key] = .sequence(Node.Sequence(children.map(filterNode)))
            return .mapping(mapping)
        }
        switch filter {
        case .expression(let text): return textNode(text)
        case .and(let children): return group("and", children)
        case .or(let children): return group("or", children)
        case .not(let children): return group("not", children)
        }
    }

    /// Sets the name a column shows (`properties: {note.status: {displayName: State}}`), or removes it for nil or empty
    /// text. The property's other settings, and the entry's spelling when it has one, stay as written.
    public mutating func setDisplayName(_ displayName: String?, for property: BasePropertyIdentifier) {
        let trimmedName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var properties = rootMapping["properties"]?.mapping ?? Node.Mapping([])
        let keyNode = properties.keys.first { keyNode in keyNode.string.map(BasePropertyIdentifier.init) == property } ?? Self.textNode(property.rawValue)
        var settings = properties[keyNode]?.mapping ?? Node.Mapping([])
        settings["displayName"] = trimmedName.isEmpty ? nil : Self.textNode(trimmedName)
        properties[keyNode] = settings.isEmpty ? nil : .mapping(settings)
        rootMapping["properties"] = properties.isEmpty ? nil : .mapping(properties)
    }

    /// Sets the summary a view shows under a column (`summaries: {note.price: Sum}`), or removes it for nil.
    public mutating func setSummary(_ summaryName: String?, for property: BasePropertyIdentifier, forViewAt viewIndex: Int) throws {
        try updateView(at: viewIndex) { viewMapping in
            var summaries = viewMapping["summaries"]?.mapping ?? Node.Mapping([])
            let keyNode = summaries.keys.first { keyNode in keyNode.string.map(BasePropertyIdentifier.init) == property }
                ?? Self.textNode(property.rawValue)
            summaries[keyNode] = summaryName.map(Self.textNode)
            viewMapping["summaries"] = summaries.isEmpty ? nil : .mapping(summaries)
        }
    }
}
