/**
 * File: BaseNoResultsView.swift
 * -----------------------------
 * Layer: UI
 * Description: What a view whose filters leave no file says: which filter left nothing, for this view or every view,
 *              with a button to edit the filters.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// One filter of a base, top level of the filters for every view or of the view's own, and where it applies.
struct BaseFilterStep: Equatable {
    let filter: BaseFilter
    let scope: BaseFilterScopeChoice

    /// The filter as it is written, or how many filters its group holds.
    var text: String {
        switch filter {
        case .expression(let expression): expression
        case .and(let filters): "all of \(filters.count) filters"
        case .or(let filters): "any of \(filters.count) filters"
        case .not(let filters): "none of \(filters.count) filters"
        }
    }

    /// The filters in the order a file passes them: every view's first, then the view's, each "all of" group by its items.
    static func steps(everyView: BaseFilter?, thisView: BaseFilter?) -> [BaseFilterStep] {
        func topLevel(_ filter: BaseFilter?, scope: BaseFilterScopeChoice) -> [BaseFilterStep] {
            guard let filter else { return [] }
            if case .and(let filters) = filter { return filters.map { item in BaseFilterStep(filter: item, scope: scope) } }
            return [BaseFilterStep(filter: filter, scope: scope)]
        }
        return topLevel(everyView, scope: .everyView) + topLevel(thisView, scope: .thisView)
    }
}

extension BaseDocumentModel {
    /// The filter that left no file in the shown view: the first whose addition to the ones before it lets nothing
    /// through. Nil when no single filter can be named, or the index cannot be read.
    func filterLeavingNothing() async -> BaseFilterStep? {
        guard let definition, let view = selectedView, !definition.hasUnreadableFilters, !view.hasUnreadableFilters else { return nil }
        let environment = BaseEvaluationEnvironment(now: .now, calendar: BaseDateFormatting.displayCalendar, declaredTypes: declaredTypes)
        var passedFilters: [BaseFilter] = []
        for step in BaseFilterStep.steps(everyView: definition.filters, thisView: view.filters) {
            passedFilters.append(step.filter)
            // An index that cannot be read names no filter.
            guard let records = try? await vaultLookup.records(passing: .and(passedFilters), environment: environment,
                                                               contextPath: contextPath, limit: 1) else { return nil }
            if records.isEmpty { return step }
        }
        return nil
    }
}

/// A view with no file to show: the filter that left nothing, and the way to change it.
struct BaseNoResultsView: View {
    let model: BaseDocumentModel
    let result: BaseQueryResult
    /// Opens the filters; nil where the base cannot be edited from here.
    let editFilters: (() -> Void)?
    @State private var emptyingFilter: BaseFilterStep?

    var body: some View {
        ContentUnavailableView {
            Label("No Results", systemImage: result.view.type.systemImage)
        } description: {
            Text(descriptionText)
        } actions: {
            if emptyingFilter != nil, let editFilters { Button("Edit Filter…", action: editFilters) }
        }
        .task(id: BaseNoResultsKey(view: result.view, sourceText: model.parsedSourceText, contentVersion: model.loadedContentVersion)) {
            emptyingFilter = result.problems.isEmpty ? await model.filterLeavingNothing() : nil
        }
    }

    private var descriptionText: String {
        guard result.problems.isEmpty else { return "Fix the problem shown above to see results." }
        guard let emptyingFilter else { return "No files match this view's filters." }
        let place = emptyingFilter.scope == .thisView ? "this view's filter" : "the filter of every view"
        return "No file passes \(place) “\(emptyingFilter.text)”."
    }
}

/// What the filter that left nothing is found again for: another view, another text of the base, a change in the vault.
private struct BaseNoResultsKey: Hashable {
    let view: BaseView
    let sourceText: String?
    let contentVersion: Int?
}
