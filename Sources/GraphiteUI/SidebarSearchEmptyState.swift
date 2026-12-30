/**
 * File: SidebarSearchEmptyState.swift
 * -----------------------------------
 * Layer: UI
 * Description: What the sidebar's search list says while it has no result to show.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI

/// What the sidebar's search says in place of results: that a query is running, why it cannot
/// run, that the vault is still being read, or that nothing matched. Every other list of the
/// vault (tags, properties, the graph, the maps) already says when the index is still being built.
enum SidebarSearchEmptyState: Equatable {
    case searching
    case problem(String)
    case stillReadingVault
    case noMatches

    /// - Parameters:
    ///   - queryProblem: Why the query cannot run, such as an invalid regular expression.
    ///   - isSearching: Whether the results shown are not yet for the query in the field: the
    ///     typing pause, or the search itself, is still running.
    ///   - isIndexUsable: Whether the index has finished a scan, now or in an earlier launch.
    static func state(queryProblem: String?, isSearching: Bool, isIndexUsable: Bool) -> SidebarSearchEmptyState {
        if let queryProblem { return .problem(queryProblem) }
        if isSearching { return .searching }
        return isIndexUsable ? .noMatches : .stillReadingVault
    }

    var message: String {
        switch self {
        case .searching: "Searching…"
        case .problem(let problem): problem
        case .stillReadingVault: "Still reading the vault; results may be incomplete."
        case .noMatches: "No matches"
        }
    }
}

/// Which answer the sidebar's search shows while the next is found: the last one stays through the typing pause and the
/// search, so the list does not blink between "No matches" and a spinner on each letter. Only a search that takes long enough
/// to notice (`DelayedAppearance.delaySeconds`) says it is searching.
struct SidebarSearchAnswerHold: Equatable {
    struct Answer: Equatable {
        let state: SidebarSearchEmptyState
        let query: String
    }

    private var lastAnswer: Answer?
    private var slowQuery: String?

    /// The answer to show for the state of the query in the field.
    func shown(_ current: Answer) -> Answer {
        guard current.state == .searching, slowQuery != current.query else { return current }
        return lastAnswer ?? current
    }

    /// Keeps an answer that is in; a running search changes nothing.
    mutating func settle(_ current: Answer) {
        if current.state != .searching { lastAnswer = current }
    }

    /// Whether an answer of an earlier search is there to keep showing.
    var hasAnswer: Bool { lastAnswer != nil }

    /// The wait for `query` begins, or begins again as the row that waits is replaced: what was said of another query is
    /// forgotten, and what was said of this one stands, or the rows would swap back and forth for as long as it runs.
    mutating func startTiming(_ query: String) {
        if slowQuery != query { slowQuery = nil }
    }

    /// The search for `query` has run long enough to say so.
    mutating func becomeSlow(_ query: String) { slowQuery = query }
}

/// The one row the sidebar's search list shows while it has no result.
struct SidebarSearchEmptyRow: View {
    let state: SidebarSearchEmptyState
    /// Whether "Searching…" stays unseen for a moment; not where the wait has already passed.
    var waitsBeforeShowing = true

    var body: some View {
        HStack(spacing: 8) {
            if state == .searching { ProgressView().controlSize(.small) }
            Text(state.message).wrappingInList()
        }
        // With no earlier answer to keep, the first search shows nothing for a moment.
        .modifier(DelayedSearchingAppearance(isSearching: state == .searching && waitsBeforeShowing))
        .foregroundStyle(GraphiteChrome.explanatoryText)
    }
}

/// Keeps the "Searching…" row unseen until the wait is long enough to notice.
private struct DelayedSearchingAppearance: ViewModifier {
    let isSearching: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if isSearching { content.appearsAfterDelay() } else { content }
    }
}
