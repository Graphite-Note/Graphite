/**
 * File: PlacePicker.swift
 * -----------------------
 * Layer: UI
 * Description: Pick on Map: a map with one pin that a tap or a click moves and that can be dragged, a field that
 *              searches for a place by name and moves the pin to the result chosen, the place under the pin, and Done
 *              and Cancel. Opened from a place property's row, a marker's Move Pin and the sidebar map's Place This
 *              Note. Its search field is PlaceSearchField.swift's; its MapKit map (`PlacePickerMapView`) and place
 *              suggestions (`PlaceSuggestions`) are in BaseMapView.swift, among the MapKit code.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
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
    let done: (BaseCoordinate) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var chosenPlace: BaseCoordinate?
    @State private var focus: PlaceSearchFocus?
    @State private var placeLookup = LatestPlaceLookup()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") {
                    placeLookup.cancel()
                    dismiss()
                }
                Spacer()
                Text("Pick on Map").font(.headline)
                Spacer()
                Button("Done") {
                    Task {
                        // A place chosen in the search is taken once Apple's Maps has answered; not found, the picker stays.
                        guard await placeLookup.waitForAnswer() else { return }
                        if let chosenPlace { done(chosenPlace) }
                        dismiss()
                    }
                }
                .bold()
                .disabled(chosenPlace == nil)
            }
            .padding(12)
            searchField
            PlacePickerMapView(place: $chosenPlace, startingPlace: startingPlace, framedPlaces: framedPlaces, accent: accent,
                               focus: focus)
            Text(chosenPlace.map(NotePlaceEditing.text(of:)) ?? Self.hint)
                .font(.callout.monospacedDigit())
                .foregroundStyle(chosenPlace == nil ? .secondary : .primary)
                .accessibilityIdentifier("PlacePickerPlace")
                .padding(10)
        }
        .frame(minWidth: 320, idealWidth: 380, minHeight: 360, idealHeight: 440)
        .onAppear { chosenPlace = startingPlace }
    }

    /// Searches for a place by name; the place chosen moves the pin and the map.
    private var searchField: some View {
        PlaceSearchField(near: chosenPlace ?? startingPlace ?? framedPlaces.first, resultsEdge: .below, lookup: placeLookup) { result in
            chosenPlace = result.place
            focus = .showing(result.place, after: focus)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .zIndex(1)
    }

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
