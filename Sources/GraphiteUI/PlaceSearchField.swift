/**
 * File: PlaceSearchField.swift
 * ----------------------------
 * Layer: UI
 * Description: The field that searches for a place by name while a place is being chosen: in Pick on Map, and in the
 *              new-note card of the vault's, the sidebar's and a base's maps. As each letter is typed it lists the places
 *              Apple's Maps suggests (`PlaceSuggestions`, in BaseMapView.swift among the MapKit code), restaurants and
 *              shops as well as towns and addresses, under or over the field, and hands the place chosen to its owner,
 *              which moves its pin and asks its map to show the place (`PlaceSearchFocus`).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A place found by name: what it is called and where it is.
struct FoundPlace: Hashable {
    let name: String
    let place: BaseCoordinate
}

/// A place found by name that a map shows: the map centres on it once per request.
struct PlaceSearchFocus: Equatable {
    let request: Int
    let place: BaseCoordinate

    /// How much of the map shows around a place found: a few streets on each side.
    static let shownSpanMeters: Double = 2_000

    /// The focus after `previous` that shows `place`.
    static func showing(_ place: BaseCoordinate, after previous: PlaceSearchFocus?) -> PlaceSearchFocus {
        PlaceSearchFocus(request: (previous?.request ?? 0) + 1, place: place)
    }
}

/// The lookup of the suggestion chosen last. A lookup asks Apple's Maps over the network, so another choice, other text or
/// the field going away can come before its answer, which then moves no pin.
@MainActor
final class LatestPlaceLookup {
    private var lookup: Task<Void, Never>?
    private var foundCount = 0

    /// Hands the place `find` gives to `found`, unless another lookup or `cancel()` came first.
    @discardableResult
    func start(_ find: @escaping @MainActor () async -> FoundPlace?, found: @escaping @MainActor (FoundPlace) -> Void) -> Task<Void, Never> {
        lookup?.cancel()
        let started = Task {
            let place = await find()
            guard !Task.isCancelled else { return }
            lookup = nil
            guard let place else { return }
            foundCount += 1
            found(place)
        }
        lookup = started
        return started
    }

    func cancel() {
        lookup?.cancel()
        lookup = nil
    }

    /// Waits for the place being looked up, so that a button pressed meanwhile acts on it, not on the pin's old place.
    /// False when it was not found or the lookup was given up; true at once when none runs.
    func waitForAnswer() async -> Bool {
        guard lookup != nil else { return true }
        let foundCountBefore = foundCount
        while let waited = lookup { await waited.value }
        return foundCount > foundCountBefore
    }
}

/// Lists the places Apple's Maps suggests as a name is typed; a tap, or Return for the first, chooses one. The list
/// stands outside the field's frame, so the field's owner draws it above the views next to it (`zIndex`).
struct PlaceSearchField: View {
    /// Where the list of places opens: under the field (a field over a map) or over it (a card at the map's bottom).
    enum ResultsEdge {
        case below
        case above
    }

    /// The place searched around, such as the pin's, so near places come first.
    let near: BaseCoordinate?
    let resultsEdge: ResultsEdge
    /// The owner's, whose buttons wait for its answer.
    let lookup: LatestPlaceLookup
    let choose: (FoundPlace) -> Void
    @State private var searchText = ""
    @State private var suggestions = PlaceSuggestions()

    var body: some View {
        TextField("Search for a Place", text: $searchText)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .onSubmit { if let first = suggestions.suggestions.first { pick(first) } }
            .accessibilityIdentifier("PlaceSearchField")
            .overlay(alignment: resultsEdge == .below ? .bottom : .top) {
                // A frame of no height at the field's edge, which the list grows out of, away from the field.
                suggestionsList
                    .frame(height: 0, alignment: resultsEdge == .below ? .top : .bottom)
                    .offset(y: resultsEdge == .below ? Self.resultsGap : -Self.resultsGap)
            }
            .onChange(of: searchText) { _, text in
                lookup.cancel()
                suggestions.suggest(for: text, near: near)
            }
            .onDisappear { lookup.cancel() }
    }

    /// The places suggested for the search text, next to the field until one is chosen or the text is cleared.
    @ViewBuilder private var suggestionsList: some View {
        if !suggestions.suggestions.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions.suggestions) { suggestion in
                        Button { pick(suggestion) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.title).foregroundStyle(.primary).lineLimit(1)
                                if let detail = suggestion.detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("PlaceSearchResult")
                        if suggestion != suggestions.suggestions.last { Divider() }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius))
            // As tall as its suggestions up to about five, then it scrolls, so it stays on a phone's screen above the
            // keyboard and inside a small map.
            .frame(maxHeight: Self.maximumListHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Looks up the place of `suggestion`, hands it to the owner and puts the list away, keeping the text in the field.
    private func pick(_ suggestion: PlaceSuggestions.Suggestion) {
        lookup.start { await suggestions.place(of: suggestion) } found: { found in
            choose(found)
            suggestions.clear()
        }
    }

    /// The space between the field and the list.
    private static let resultsGap: CGFloat = 4
    /// The tallest the list grows, about five suggestions.
    private static let maximumListHeight: CGFloat = 240
}
