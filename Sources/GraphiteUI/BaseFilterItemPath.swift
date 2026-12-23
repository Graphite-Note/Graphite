/**
 * File: BaseFilterItemPath.swift
 * ------------------------------
 * Layer: UI
 * Description: Addresses a line inside the filter builder's nested groups, for the sheet's navigation, and the screens
 *              the Filter sheet pushes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// The positions leading to a line: `[2]` is the third line of the top group, `[2, 0]` the first line of the group on
/// that line. An empty path is the top group itself.
typealias BaseFilterItemPath = [Int]

/// The screens the Filter sheet pushes.
enum BaseFilterRoute: Hashable {
    /// Choose the property of a new condition, added to the group at the path.
    case addCondition(group: BaseFilterItemPath)
    case condition(item: BaseFilterItemPath)
    case group(item: BaseFilterItemPath)
    case expression(item: BaseFilterItemPath)
}

extension BaseFilterGroup {
    /// The group at `path`, nil when the path leads nowhere (a line removed meanwhile).
    func group(at path: BaseFilterItemPath) -> BaseFilterGroup? {
        guard let first = path.first else { return self }
        guard items.indices.contains(first), case .group(let nested) = items[first] else { return nil }
        return nested.group(at: Array(path.dropFirst()))
    }

    /// The line at `path`, nil when the path leads nowhere.
    func item(at path: BaseFilterItemPath) -> BaseFilterItem? {
        guard let last = path.last, let parent = group(at: Array(path.dropLast())), parent.items.indices.contains(last) else { return nil }
        return parent.items[last]
    }

    /// Changes the group at `path`; nothing when the path leads nowhere.
    mutating func updateGroup(at path: BaseFilterItemPath, _ change: (inout BaseFilterGroup) -> Void) {
        guard let first = path.first else { return change(&self) }
        guard items.indices.contains(first), case .group(var nested) = items[first] else { return }
        nested.updateGroup(at: Array(path.dropFirst()), change)
        items[first] = .group(nested)
    }

    /// Replaces the line at `path`, or removes it with nil.
    mutating func setItem(_ item: BaseFilterItem?, at path: BaseFilterItemPath) {
        guard let last = path.last else { return }
        updateGroup(at: Array(path.dropLast())) { parent in
            guard parent.items.indices.contains(last) else { return }
            if let item { parent.items[last] = item } else { parent.items.remove(at: last) }
        }
    }

    /// Adds a line at the end of the group at `path` and returns the new line's path.
    mutating func append(_ item: BaseFilterItem, toGroupAt path: BaseFilterItemPath) -> BaseFilterItemPath {
        var position = 0
        updateGroup(at: path) { parent in
            parent.items.append(item)
            position = parent.items.count - 1
        }
        return path + [position]
    }
}

/// The line one editor of the Filter sheet changes, held as the editor last saw or wrote it. A line is found by its
/// position, and removing it moves the next line into that position, so every write first checks that the line there is
/// still this one: a write after a removal, or after the lines moved, changes nothing instead of another line.
struct BaseFilterLineEditing: Equatable {
    let path: BaseFilterItemPath
    /// The line as this editor shows it; nil once it was removed or could not be found.
    private(set) var line: BaseFilterItem?

    init(path: BaseFilterItemPath, in group: BaseFilterGroup?) {
        self.path = path
        line = group?.item(at: path)
    }

    /// Writes `newLine` in place of this line. Nothing changes, and false comes back, when this line is no longer at
    /// its position.
    @discardableResult
    mutating func replace(with newLine: BaseFilterItem, in group: inout BaseFilterGroup) -> Bool {
        guard let line, group.item(at: path) == line else { return false }
        group.setItem(newLine, at: path)
        self.line = newLine
        return true
    }

    /// Removes this line, when it is still at its position; afterwards the editor writes nothing.
    mutating func remove(from group: inout BaseFilterGroup) {
        if let line, group.item(at: path) == line { group.setItem(nil, at: path) }
        line = nil
    }
}

extension BaseFilterCondition {
    /// The value the typed text gives this condition; nil leaves the condition as it is. Text the field already showed
    /// changes nothing, so opening a condition never rewrites `5` as `"5"` or `" - "` as `"-"`.
    func value(typed typedText: String, kind: BaseFilterValueKind) -> BaseFilterValue? {
        // A new condition left without a value stays unfinished, and is not written, rather than comparing with "".
        guard typedText != value.fieldText else { return nil }
        let trimmed = typedText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty, value == .none { return nil }
        switch kind {
        case .number:
            return PropertyNumberText.number(from: trimmed).map(BaseFilterValue.number)
        case .tag:
            return .text(trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed)
        case .date, .folder:
            return nil
        case .text, .list, .checkbox:
            // A formula has no declared type: a number stays one while a number is typed over it.
            if case .number = value, let number = PropertyNumberText.number(from: trimmed) { return .number(number) }
            return .text(trimmed)
        }
    }

    /// The conditions the page lists for a kind of property, with this condition's own first when it is none of them: a line
    /// written by hand or by Obsidian (`due != "2026-12-01"`) can compare in a way the page does not offer.
    func offeredOperators(kind: BaseFilterValueKind) -> [BaseFilterOperator] {
        let isNoteProperty = if case .note = property { true } else { false }
        let offered = BaseFilterOperator.operators(for: kind, isNoteProperty: isNoteProperty)
        return offered.contains(filterOperator) ? offered : [filterOperator] + offered
    }

    /// The value the condition's page leaves it with: what was typed, or for a date never touched in the calendar, the day
    /// the calendar showed as chosen; nil leaves the condition as it is.
    func value(leavingPageWithTyped typedText: String, kind: BaseFilterValueKind, shownDay: Date) -> BaseFilterValue? {
        guard kind == .date else { return value(typed: typedText, kind: kind) }
        return value == .none ? .date(BaseFilterDay.text(for: shownDay)) : nil
    }

    /// The day the condition compares with, also when it is written as text: `due == "2026-12-01"` is how Obsidian's filter
    /// editor writes it, with a time after the day for a property with a time. Nil for a condition without a day.
    var comparedDay: Date? {
        switch value {
        case .date(let day): BaseFilterDay.date(from: day)
        case .text(let text): BaseFilterDay.date(from: String(text.prefix(10)))
        case .none, .number: nil
        }
    }

    /// A new condition on a property, with the condition people choose most for its kind.
    static func starting(on property: BasePropertyIdentifier, kind: BaseFilterValueKind) -> BaseFilterCondition {
        let filterOperator: BaseFilterOperator
        switch kind {
        case .text, .number, .date: filterOperator = .isEqual
        case .list: filterOperator = .contains
        case .checkbox: filterOperator = .isChecked
        case .folder: filterOperator = .isInFolder
        case .tag: filterOperator = .hasTag
        }
        return BaseFilterCondition(property: property, filterOperator: filterOperator)
    }
}
