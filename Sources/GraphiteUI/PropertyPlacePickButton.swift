/**
 * File: PropertyPlacePickButton.swift
 * -----------------------------------
 * Layer: UI
 * Description: Pick on Map after a place property's value in the Properties panel: shown for the properties the vault
 *              places notes by and for any value that reads as a place, it opens the picker and writes the place chosen
 *              in the form the value has. A place property just added opens it at once, as a Select opens its
 *              choices, and a value with no place yet starts on the vault's placed notes. A value with a place also
 *              offers Add Another Place and Show on Map in the button's menu; with several, the button adds one.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore

/// What Pick on Map is open for in a property's row.
enum PropertyPlacePick: Hashable, Identifiable {
    /// The place at an index of the value's, which the place chosen replaces; the first of an empty value.
    case place(at: Int)
    /// One more place.
    case another

    var id: Self { self }

    /// The place the picker opens on.
    func startingPlace(among places: [BaseCoordinate]) -> BaseCoordinate? {
        guard case .place(let placeIndex) = self, places.indices.contains(placeIndex) else { return nil }
        return places[placeIndex]
    }

    /// `places` with the place chosen.
    func places(_ places: [BaseCoordinate], choosing place: BaseCoordinate) -> [BaseCoordinate] {
        switch self {
        case .place(let placeIndex): NotePlaceEditing.places(places, settingPlaceAt: placeIndex, to: place)
        case .another: places + [place]
        }
    }
}

/// The places of a list property, one chip each: a tap moves the place on the map, the × takes it away, the + adds one.
struct PropertyPlacesList: View {
    let property: NoteProperty
    let declaredType: PropertyType?
    /// The × of each place and the +.
    let showsEditingControls: Bool
    let hasLargeRemoveTargets: Bool
    /// Opens Pick on Map; nil while the note is only shown.
    let pick: ((PropertyPlacePick) -> Void)?
    let commit: (PropertyValue) -> Void

    var body: some View {
        let places = NotePlaceEditing.places(in: property.value)
        let move = pick.map { pick in { placeIndex in pick(.place(at: placeIndex)) } }
        WrappingRowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            PropertyItems(items: places.map(NotePlaceEditing.text(of:)), style: .plain, isEditable: showsEditingControls, follow: nil,
                          hasLargeRemoveTargets: hasLargeRemoveTargets, choose: move) { remainingTexts in
                let remainingPlaces = remainingTexts.compactMap { text in BaseCoordinate(value: .string(text)) }
                commit(NotePlaceEditing.value(for: remainingPlaces, replacing: property.value, declaredType: declaredType))
            }
            if showsEditingControls, let pick { PropertyAddValueButton(title: PropertyAnotherValue.placeTitle) { pick(.another) } }
        }
    }
}

/// The Pick on Map button of one property row that holds a place or is for one.
struct PropertyPlacePickButton: View {
    let property: NoteProperty
    let declaredType: PropertyType?
    let suggestions: PropertySuggestionLookup?
    /// The value is places and nothing else, so more can be added to it.
    let canAddPlaces: Bool
    /// What the picker is open for; the row opens it for a place property just added, a place's chip and its +.
    @Binding var pick: PropertyPlacePick?
    let commit: (PropertyValue) -> Void
    /// Where the vault's placed notes are, framed when the value holds no place.
    @State private var vaultPlaces: [BaseCoordinate] = []

    private var places: [BaseCoordinate] { NotePlaceEditing.places(in: property.value) }

    /// Pick on Map; with a place written, a menu that also offers Add Another Place and Show on Map, the tap still
    /// picking. With several places the tap adds one, as each place's own chip moves it.
    @ViewBuilder private var pickButton: some View {
        let places = places
        let showOnMap = suggestions?.showOnMap
        if !places.isEmpty, canAddPlaces || showOnMap != nil {
            Menu {
                if places.count == 1 { Button("Pick on Map…", systemImage: "mappin.and.ellipse") { pick = .place(at: 0) } }
                if canAddPlaces { Button(PropertyAnotherValue.placeTitle + "…", systemImage: "plus") { pick = .another } }
                if let showOnMap { Button("Show on Map", systemImage: "map", action: showOnMap) }
            } label: {
                Label(places.count == 1 ? "Pick on Map" : PropertyAnotherValue.placeTitle, systemImage: "mappin.and.ellipse")
            } primaryAction: {
                pick = places.count > 1 && canAddPlaces ? .another : .place(at: 0)
            }
            .menuIndicator(.hidden)
        } else {
            Button("Pick on Map", systemImage: "mappin.and.ellipse") { pick = .place(at: 0) }
        }
    }

    var body: some View {
        pickButton
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Pick on Map")
            .popover(item: $pick) { pick in
                let places = places
                PlacePicker(startingPlace: pick.startingPlace(among: places), framedPlaces: places.isEmpty ? vaultPlaces : places) { place in
                    write(place, for: pick)
                }
                .presentationCompactAdaptation(.sheet)
                .laidOutAsAPanel()
            }
            .padding(.leading, 6)
            .task(id: pick) {
                guard pick != nil, places.isEmpty else { return }
                vaultPlaces = await suggestions?.placedCoordinates?() ?? []
            }
    }

    /// Writes the place chosen among the value's others. A value with something else in it is replaced by the place.
    private func write(_ place: BaseCoordinate, for pick: PropertyPlacePick) {
        let chosenPlaces = canAddPlaces ? pick.places(places, choosing: place) : [place]
        commit(NotePlaceEditing.value(for: chosenPlaces, replacing: property.value, declaredType: declaredType))
    }
}
