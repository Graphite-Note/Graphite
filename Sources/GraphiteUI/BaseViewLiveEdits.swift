/**
 * File: BaseViewLiveEdits.swift
 * -----------------------------
 * Layer: UI
 * Description: The selected view's sort, grouping, columns, column names and summaries, each changed from what the
 *              file holds when the change's turn comes and saved at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

extension BaseDocumentModel {
    /// Changes the selected view's sort; nothing is saved when the sort stays the same.
    @discardableResult
    func changeSort(_ transform: ([BaseSortKey]) -> [BaseSortKey]) async -> Bool {
        guard let view = selectedView else { return false }
        let newSort = transform(view.sort)
        guard newSort != view.sort else { return false }
        return await editSelectedView { editor, viewPosition in try editor.setSort(newSort, forViewAt: viewPosition) }
    }

    /// Changes the selected view's columns (`order`); a view always keeps one column.
    @discardableResult
    func changeColumns(_ transform: ([BasePropertyIdentifier]) -> [BasePropertyIdentifier]) async -> Bool {
        guard let view = selectedView else { return false }
        let newOrder = transform(view.visibleProperties)
        guard !newOrder.isEmpty, newOrder != view.visibleProperties else { return false }
        return await editSelectedView { editor, viewPosition in try editor.setOrder(newOrder, forViewAt: viewPosition) }
    }

    @discardableResult
    func setGrouping(_ groupBy: BaseSortKey?) async -> Bool {
        guard let view = selectedView, view.groupBy != groupBy else { return false }
        return await editSelectedView { editor, viewPosition in try editor.setGroupBy(groupBy, forViewAt: viewPosition) }
    }

    /// Names a column for every view of the base, or gives it back its own name for empty text.
    @discardableResult
    func setColumnName(_ name: String, of property: BasePropertyIdentifier) async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentName = definition?.displayNames[property] ?? ""
        guard trimmedName != currentName, !(trimmedName == property.defaultDisplayName && currentName.isEmpty) else { return false }
        return await editDefinition { editor in editor.setDisplayName(trimmedName == property.defaultDisplayName ? nil : trimmedName, for: property) } != nil
    }

    @discardableResult
    func setSummary(_ summaryName: String?, of property: BasePropertyIdentifier) async -> Bool {
        guard let view = selectedView, view.summaries[property] != summaryName else { return false }
        return await editSelectedView { editor, viewPosition in try editor.setSummary(summaryName, for: property, forViewAt: viewPosition) }
    }

    /// Sets the limit of the selected view, or of `target`; nil shows every note.
    @discardableResult
    func setLimit(_ limit: Int?, of target: BaseViewTarget? = nil) async -> Bool {
        guard let view = targetedView(target), view.limit != limit else { return false }
        return await editView(BaseViewTarget(view)) { editor, viewPosition in try editor.setLimit(limit, forViewAt: viewPosition) }
    }
}

/// The words a sort or a summary shows for a kind of property.
enum BaseSortWords {
    static func title(_ direction: BaseSortDirection, kind: BaseFilterValueKind) -> String {
        let isAscending = direction == .ascending
        switch kind {
        case .number: return isAscending ? "Smallest First" : "Largest First"
        case .date: return isAscending ? "Oldest First" : "Newest First"
        case .checkbox: return isAscending ? "Unchecked First" : "Checked First"
        case .text, .list, .folder, .tag: return isAscending ? "A to Z" : "Z to A"
        }
    }

    /// The summaries Obsidian computes for a kind of property, by the names the file writes.
    static func summaryNames(for kind: BaseFilterValueKind) -> [String] {
        switch kind {
        case .number: BaseSummaryCalculator.numberSummaryNames + BaseSummaryCalculator.anySummaryNames
        case .date: BaseSummaryCalculator.dateSummaryNames + BaseSummaryCalculator.anySummaryNames
        case .checkbox: BaseSummaryCalculator.checkboxSummaryNames + BaseSummaryCalculator.anySummaryNames
        case .text, .list, .folder, .tag: BaseSummaryCalculator.anySummaryNames
        }
    }

    /// A summary's name in words.
    static func summaryTitle(_ name: String) -> String {
        switch name {
        case "Stddev": "Standard Deviation"
        case "Min": "Smallest"
        case "Max": "Largest"
        case "Unique": "Unique Values"
        case "Empty": "Empty Count"
        case "Filled": "Filled Count"
        default: name
        }
    }
}
