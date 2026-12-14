/**
 * File: PlacePicker.swift
 * -----------------------
 * Layer: UI
 * Description: Pick on Map: a map with one pin that a tap or a click moves and that can be dragged, a field that
 *              searches for a place by name and moves the pin to the result chosen, the place under the pin, and Done
 *              and Cancel. Opened from a place property's row, a marker's Move Pin and the sidebar map's Place This
 *              Note. Its MapKit map (`PlacePickerMapView`) and search (`PlaceSearch`) are in BaseMapView.swift, among
 *              the MapKit code.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the picker starts from: the place it opens on, if any, and the places it frames otherwise.
struct PlacePickerRequest: Identifiable {
    let id = UUID()
    /// The note whose place is picked, for Move Pin and Place This Note; nil for a property's row, which writes itself.
    var notePath: VaultPath?
    var startingPlace: BaseCoordinate?
}

/// The picker's content: the title, the map, the place and its buttons. `done` is given the place chosen.
struct PlacePicker: View {
    let startingPlace: BaseCoordinate?
    /// Framed when there is no starting place, such as the vault's placed notes.
    let framedPlaces: [BaseCoordinate]
    /// Times the pause in typing before a search, so a test can move time by hand.
    var clock: any ApplicationClock = LiveApplicationClock()
    let done: (BaseCoordinate) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var chosenPlace: BaseCoordinate?
    @State private var searchText = ""
    @State private var searchResults: [PlaceSearch.Result] = []
    @State private var focus: PlacePickerFocus?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text("Pick on Map").font(.headline)
                Spacer()
                Button("Done") {
                    if let chosenPlace { done(chosenPlace) }
                    dismiss()
                }
                .bold()
                .disabled(chosenPlace == nil)
            }
            .padding(12)
            searchField
            PlacePickerMapView(place: $chosenPlace, startingPlace: startingPlace, framedPlaces: framedPlaces, accent: accent,
                               focus: focus)
                .overlay(alignment: .top) { searchResultsList }
            Text(chosenPlace.map(NotePlaceEditing.text(of:)) ?? Self.hint)
                .font(.callout.monospacedDigit())
                .foregroundStyle(chosenPlace == nil ? .secondary : .primary)
                .accessibilityIdentifier("PlacePickerPlace")
                .padding(10)
        }
        .frame(minWidth: 320, idealWidth: 380, minHeight: 360, idealHeight: 440)
        .onAppear { chosenPlace = startingPlace }
        .task(id: searchText) {
            guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { searchResults = []; return }
            do { try await clock.sleep(for: Self.typingPause) } catch { return } // Typing went on: this text is not searched.
            let found = await PlaceSearch.results(for: searchText, near: chosenPlace ?? startingPlace ?? framedPlaces.first)
            if !Task.isCancelled { searchResults = found }
        }
    }

    /// Searches for a place by name as it is typed; Return chooses the first place found.
    private var searchField: some View {
        TextField("Search for a Place", text: $searchText)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .onSubmit { if let first = searchResults.first { choose(first) } }
            .accessibilityIdentifier("PlacePickerSearch")
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }

    /// The places found for the search text, over the top of the map until one is chosen or the text is cleared.
    @ViewBuilder private var searchResultsList: some View {
        if !searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(searchResults) { result in
                    Button { choose(result) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.name).foregroundStyle(.primary)
                            if let detail = result.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("PlacePickerSearchResult")
                    if result != searchResults.last { Divider() }
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
    }

    /// Moves the pin to `result` and shows it, and puts the list away.
    private func choose(_ result: PlaceSearch.Result) {
        chosenPlace = result.place
        focus = PlacePickerFocus(request: (focus?.request ?? 0) + 1, place: result.place)
        searchResults = []
    }

    /// How long typing rests before the text is searched, so each key does not start a search.
    static let typingPause = Duration.milliseconds(300)

    #if canImport(UIKit)
    static let hint = "Tap the map to drop the pin."
    #else
    static let hint = "Click the map to drop the pin."
    #endif
}

/// Shows `PlacePicker` for `request`: a popover on the iPad and the Mac, a sheet on the iPhone.
struct PlacePickerPresentation: ViewModifier {
    @Binding var request: PlacePickerRequest?
    let framedPlaces: [BaseCoordinate]
    let done: (BaseCoordinate, PlacePickerRequest) -> Void

    func body(content: Content) -> some View {
        content.popover(item: $request) { shownRequest in
            PlacePicker(startingPlace: shownRequest.startingPlace, framedPlaces: framedPlaces) { place in done(place, shownRequest) }
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.large])
        }
    }
}
