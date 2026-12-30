/**
 * File: SidebarSearchSuggestionList.swift
 * ---------------------------------------
 * Layer: UI
 * Description: The iPhone's lists around the sidebar's search: what the field suggests (the lists of tags and properties,
 *              recent searches, operators one tap away, the vault's tags and property names) and what the results say when
 *              nothing matched.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The suggestions under the sidebar's search field.
struct SidebarSearchSuggestionList: View {
    let query: String
    let recentSearches: RecentSearches
    /// The vault's tags, property names or values after `tag:` or `[`, with the completion each one makes.
    let vaultSuggestions: [PropertySuggestions.Suggestion]
    let vaultCompletion: SearchTermCompletion?
    let usesPhoneLayout: Bool
    /// Whether the list of operators is open; the sidebar keeps it, as the suggestions are made again each time they show.
    let isOperatorListOpen: Bool
    /// The lists an iPhone opens from here (Tags, Properties); none elsewhere.
    let offeredPanels: [SidebarPanel]
    let showPanel: (SidebarPanel) -> Void
    let clearRecentSearches: () -> Void

    private var plan: SearchSuggestionPlan {
        SearchSuggestionPlan(query: query, recentSearches: recentSearches, usesPhoneLayout: usesPhoneLayout, isOperatorListOpen: isOperatorListOpen,
                             offeredPanels: offeredPanels)
    }

    /// Whether there is nothing to suggest, so the system shows the list behind.
    var isEmpty: Bool {
        let currentPlan = plan
        return (vaultCompletion == nil || vaultSuggestions.isEmpty) && currentPlan.panels.isEmpty && currentPlan.recentSearches.isEmpty
            && !currentPlan.offersOperatorList && currentPlan.operators.isEmpty
    }

    var body: some View {
        vaultRows
        let currentPlan = plan
        ForEach(currentPlan.panels) { panel in
            Button(panel.title, systemImage: panel.systemImage) { showPanel(panel) }
                // The label colour, as the row of the operators below.
                .foregroundStyle(Color.primary)
                .accessibilityHint("Lists the vault's \(panel.title.lowercased())")
        }
        ForEach(currentPlan.recentSearches, id: \.self) { recentSearch in
            Label(recentSearch, systemImage: "clock.arrow.circlepath").searchCompletion(recentSearch)
        }
        if query.isEmpty && !currentPlan.recentSearches.isEmpty {
            Button("Clear Recent Searches", systemImage: "xmark.circle", action: clearRecentSearches)
                .foregroundStyle(GraphiteChrome.explanatoryText)
        }
        if currentPlan.offersOperatorList {
            // A plain button would close the suggestions; a completion keeps them open, and the sidebar reads its text as the
            // choice to open or close the operators (`SearchSuggestionPlan.operatorListToggleText`).
            Label(isOperatorListOpen ? "Hide Search Options" : "Search Options…",
                  systemImage: isOperatorListOpen ? "chevron.up" : "slider.horizontal.3")
                // The label colour: `.secondary` over the suggestions' tint came to about 2.3:1 (iPhone review, 2026-12-03).
                .foregroundStyle(Color.primary)
                .searchCompletion(SearchSuggestionPlan.operatorListToggleText)
        }
        operatorRows(currentPlan.operators)
    }

    /// The vault's tags, property names or values after `tag:` or `[`.
    @ViewBuilder private var vaultRows: some View {
        if let vaultCompletion {
            ForEach(vaultSuggestions) { suggestion in
                Label {
                    HStack {
                        Text(suggestion.text)
                        Spacer(minLength: 8)
                        Text(suggestion.countText).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText)
                    }
                } icon: {
                    Image(systemName: suggestion.systemImage)
                }
                .searchCompletion(vaultCompletion.completion(of: query, choosing: suggestion.text))
            }
        }
    }

    private func operatorRows(_ operators: [SearchOperatorSuggestion]) -> some View {
        ForEach(operators) { suggestion in
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.syntax).font(.body.monospaced())
                    // A grey of its own: `.secondary` takes the suggestions' tint, a pale blue measured at 2.1:1 on white (2026-12-04).
                    Text(suggestion.summary).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText)
                }
            } icon: {
                Image(systemName: "magnifyingglass")
            }
            .searchCompletion(suggestion.completion(after: query))
        }
    }
}

/// The one place the sidebar's results say they have nothing to show: a query running, a problem, the vault still being
/// read, or no match; on a phone the last one suggests what to try.
struct SidebarSearchEmptyContent: View {
    let state: SidebarSearchEmptyState
    let query: String
    let usesPhoneLayout: Bool
    /// The names the search matched above the text's results; when some did, a line says no text did.
    var nameFilter: FileTreeFilter?
    /// Runs another search, as when a suggested wider one is tapped.
    let search: (String) -> Void
    @State private var answers = SidebarSearchAnswerHold()

    private var current: SidebarSearchAnswerHold.Answer { SidebarSearchAnswerHold.Answer(state: state, query: query) }

    var body: some View {
        rows(of: answers.shown(current))
            .onChange(of: current, initial: true) { _, answer in answers.settle(answer) }
            .task(id: query) {
                answers.startTiming(query)
                do { try await LiveApplicationClock().sleep(for: .seconds(DelayedAppearance.delaySeconds)) } catch { return } // A newer query.
                answers.becomeSlow(query)
            }
    }

    @ViewBuilder private func rows(of answer: SidebarSearchAnswerHold.Answer) -> some View {
        if answer.state == .noMatches && (nameFilter?.result?.matchCount ?? 0) > 0 {
            Text("No Note's Text Contains “\(answer.query.trimmingCharacters(in: .whitespaces))”").font(.subheadline)
                .foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
        } else if usesPhoneLayout && answer.state == .noMatches {
            SidebarSearchNoResultsRows(query: answer.query, search: search)
        } else {
            SidebarSearchEmptyRow(state: answer.state, waitsBeforeShowing: !answers.hasAnswer)
        }
    }
}

/// What the sidebar's results say when a search found nothing, on the phone: the query, wider searches one tap away, and
/// what to try.
struct SidebarSearchNoResultsRows: View {
    let query: String
    let search: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No Results for “\(query.trimmingCharacters(in: .whitespaces))”").font(.headline)
            ForEach(SearchNoResultsAdvice.tips(for: query), id: \.self) { tip in
                Text(tip).font(.subheadline).foregroundStyle(GraphiteChrome.explanatoryText)
            }
        }
        .padding(.vertical, 4)
        ForEach(SearchNoResultsAdvice.widerQueries(for: query), id: \.self) { widerQuery in
            Button { search(widerQuery) } label: {
                Label("Search for “\(widerQuery)”", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: GraphiteChrome.minimumTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }
}
