/**
 * File: BaseFilterGroup.swift
 * ---------------------------
 * Layer: Core
 * Description: A base's filters as the filter builder shows them: an "all of", "any of" or "none of" group of
 *              conditions, typed expressions and groups, converted to and from Obsidian's and / or / not filters.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// How a group combines what it holds, as Obsidian writes it: `and`, `or`, `not`.
public enum BaseFilterGroupMode: String, CaseIterable, Hashable, Sendable {
    case all, any, none

    /// The words the builder shows: "Show notes that match all of these".
    public var title: String {
        switch self {
        case .all: "all of"
        case .any: "any of"
        case .none: "none of"
        }
    }
}

/// One line of a filter group.
public indirect enum BaseFilterItem: Hashable, Sendable {
    /// A condition built from pickers.
    case condition(BaseFilterCondition)
    /// An expression the pickers cannot show, kept and edited as text.
    case expression(String)
    case group(BaseFilterGroup)

    /// The item as Obsidian's filter value.
    var filter: BaseFilter {
        switch self {
        case .condition(let condition): .expression(condition.expressionText)
        case .expression(let text): .expression(text)
        case .group(let group): group.filter
        }
    }

    init(_ filter: BaseFilter) {
        switch filter {
        case .expression(let text):
            self = BaseFilterCondition(expressionText: text).map(BaseFilterItem.condition) ?? .expression(text)
        case .and, .or, .not:
            self = .group(BaseFilterGroup(filter))
        }
    }
}

/// Filters as a group the builder edits. Reading a filter and writing the group back gives a filter that means the
/// same: a condition is written as the expression it was read from would be read.
public struct BaseFilterGroup: Hashable, Sendable {
    public var mode: BaseFilterGroupMode
    public var items: [BaseFilterItem]

    public init(mode: BaseFilterGroupMode = .all, items: [BaseFilterItem] = []) {
        self.mode = mode
        self.items = items
    }

    /// The group a filter is read as: a single expression is a group of one, so "all of" with one line.
    public init(_ filter: BaseFilter?) {
        switch filter {
        case nil: self.init()
        case .expression(let text)?: self.init(mode: .all, items: [BaseFilterItem(.expression(text))])
        case .and(let children)?: self.init(mode: .all, items: children.map(BaseFilterItem.init))
        case .or(let children)?: self.init(mode: .any, items: children.map(BaseFilterItem.init))
        case .not(let children)?: self.init(mode: .none, items: children.map(BaseFilterItem.init))
        }
    }

    /// The group as Obsidian's filter value: nil when it holds nothing, so the file loses its `filters` key.
    public var filterOrNil: BaseFilter? { isEmpty ? nil : filter }

    var filter: BaseFilter {
        let children = items.filter { item in !item.isEmptyLine }.map(\.filter)
        switch mode {
        case .all: return .and(children)
        case .any: return .or(children)
        case .none: return .not(children)
        }
    }

    /// Whether nothing in the group filters: no line, or only blank expressions and empty groups.
    public var isEmpty: Bool { items.allSatisfy(\.isEmptyLine) }

    /// The number of conditions in the group and its groups, for the Filter button's count.
    public var conditionCount: Int {
        items.reduce(0) { count, item in
            switch item {
            case .condition: count + 1
            case .expression(let text): count + (text.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : 1)
            case .group(let group): count + group.conditionCount
            }
        }
    }
}

extension BaseFilterItem {
    var isEmptyLine: Bool {
        switch self {
        case .condition: false
        case .expression(let text): text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .group(let group): group.isEmpty
        }
    }
}
