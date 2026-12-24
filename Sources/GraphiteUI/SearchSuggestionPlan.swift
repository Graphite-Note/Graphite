/**
 * File: SearchSuggestionPlan.swift
 * --------------------------------
 * Layer: UI
 * Description: What the iPhone's search field offers around the query: before anything is typed the lists that find notes by
 *              tag or property and the recent searches, the operators one tap away instead of all eleven at once, and,
 *              when nothing matched, what to try instead.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// The suggestions listed under the search field for the query as typed.
struct SearchSuggestionPlan: Equatable {
    /// The lists that find notes another way than by words (Tags, Properties), while the query is empty.
    let panels: [SidebarPanel]
    /// Searches run before, newest first, while the query is empty; none once something is typed.
    let recentSearches: [String]
    /// Whether a row opens and closes the list of operators.
    let offersOperatorList: Bool
    /// The operators listed.
    let operators: [SearchOperatorSuggestion]

    /// The text the row that opens or closes the operators completes the field with: a zero-width space, which the sidebar
    /// takes as the choice and clears.
    static let operatorListToggleText = "\u{200B}"

    /// - Parameters:
    ///   - usesPhoneLayout: False elsewhere than on a phone: the operators are listed whenever a term could begin, as before,
    ///     and no recent searches are offered.
    ///   - isOperatorListOpen: Whether the person opened the list of operators.
    ///   - offeredPanels: The lists an iPhone reaches from its search (`SidebarPanel.reachedFromSearch`); none elsewhere, where
    ///     they are beside the files.
    init(query: String, recentSearches: RecentSearches, usesPhoneLayout: Bool, isOperatorListOpen: Bool, offeredPanels: [SidebarPanel] = []) {
        panels = query.isEmpty ? offeredPanels : []
        guard usesPhoneLayout else {
            self.recentSearches = []
            offersOperatorList = false
            operators = SearchOperatorSuggestion.offered(after: query)
            return
        }
        // Only before anything is typed: a list of suggestions over the results would hide them while the words are typed.
        self.recentSearches = query.isEmpty ? recentSearches.queries : []
        // A term can begin on an empty query and after a space; in the middle of a word the operators do not apply.
        offersOperatorList = query.isEmpty || query.hasSuffix(" ")
        operators = offersOperatorList && isOperatorListOpen ? SearchOperatorSuggestion.all : []
    }
}

extension SidebarPanel {
    /// The lists a phone reaches from its search, of those `available`: Tags and Properties, which find notes as a search does,
    /// and Bookmarks where they are not listed above the files, as with the library in the list's place.
    static func reachedFromSearch(among available: [SidebarPanel], listsBookmarksAboveFiles: Bool) -> [SidebarPanel] {
        available.filter { panel in panel == .tags || panel == .properties || (panel == .bookmarks && !listsBookmarksAboveFiles) }
    }
}

/// What to say and offer when a search found nothing.
enum SearchNoResultsAdvice {
    /// The most narrower-to-wider searches offered.
    static let maximumSuggestionCount = 2

    /// Whether a word of the query is an operator (`tag:work`, `-path:Archive`, `[status:draft]`).
    static func isOperatorTerm(_ term: String) -> Bool {
        let unnegated = term.hasPrefix("-") ? String(term.dropFirst()) : term
        if unnegated.hasPrefix("[") { return true }
        return SearchOperatorSuggestion.all.contains { suggestion in suggestion.syntax != "[" && unnegated.lowercased().hasPrefix(suggestion.syntax) }
    }

    /// Wider searches to try: the query without its operators, then without its last word.
    static func widerQueries(for query: String) -> [String] {
        let terms = SearchQueryParser.writtenTerms(in: query)
        // One side of an `OR` alone finds no more than both.
        guard !terms.contains("OR") else { return [] }
        let plainTerms = terms.filter { term in !isOperatorTerm(term) }
        var candidates: [String] = []
        if plainTerms.count < terms.count { candidates.append(plainTerms.joined(separator: " ")) }
        if terms.count > 1 { candidates.append(terms.dropLast().joined(separator: " ")) }
        var wider: [String] = []
        for candidate in candidates where !candidate.isEmpty && candidate != query.trimmingCharacters(in: .whitespaces) && !wider.contains(candidate) {
            wider.append(candidate)
        }
        return Array(wider.prefix(maximumSuggestionCount))
    }

    /// What the person can try, in plain words.
    static func tips(for query: String) -> [String] {
        let hasOperator = SearchQueryParser.writtenTerms(in: query).contains(where: isOperatorTerm)
        return [hasOperator ? "An operator such as tag: or path: narrows a search. Take one away to widen it." : "Check the spelling, or try fewer words.",
                "Names and the text of every note were searched."]
    }
}
