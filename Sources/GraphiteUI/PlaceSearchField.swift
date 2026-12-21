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
 * Version: 0.1
 * Date: 21/12/2026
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
            .onChange(of: searchText) { _, text in suggestions.suggest(for: text, near: near) }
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
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            // As tall as its suggestions up to about five, then it scrolls, so it stays on a phone's screen above the
            // keyboard and inside a small map.
            .frame(maxHeight: Self.maximumListHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Looks up the place of `suggestion`, hands it to the owner and puts the list away, keeping the text in the field.
    private func pick(_ suggestion: PlaceSuggestions.Suggestion) {
        Task {
            guard let found = await suggestions.place(of: suggestion) else { return }
            choose(found)
            suggestions.clear()
        }
    }

    /// The space between the field and the list.
    private static let resultsGap: CGFloat = 4
    /// The tallest the list grows, about five suggestions.
    private static let maximumListHeight: CGFloat = 240
}
