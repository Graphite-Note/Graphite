/**
 * File: PropertyPlacePickButton.swift
 * -----------------------------------
 * Layer: UI
 * Description: Pick on Map after a place property's value in the Properties panel: shown for the properties the vault
 *              places notes by and for any value that reads as a place, it opens the picker and writes the place chosen
 *              in the form the value has. A place property just added opens it at once, as a Select opens its
 *              choices, and a value with no place yet starts on the vault's placed notes. A value with a place also
 *              offers Show on Map in the button's menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The Pick on Map button of one property row; nothing for a property that is not a place.
struct PropertyPlacePickButton: View {
    let property: NoteProperty
    let declaredType: PropertyType?
    let suggestions: PropertySuggestionLookup?
    /// The picker is open; the row opens it for a place property just added.
    @Binding var isPicking: Bool
    let commit: (PropertyValue) -> Void
    /// The property is one the vault places notes by (`PlacedNote.propertyNames`).
    @State private var isPlaceProperty = false
    /// Where the vault's placed notes are, framed when the value holds no place.
    @State private var framedPlaces: [BaseCoordinate] = []

    /// Pick on Map; with a place written, a menu that also offers Show on Map, the tap still picking.
    @ViewBuilder private var pickButton: some View {
        if let showOnMap = suggestions?.showOnMap, NotePlaceEditing.isPlace(property.value) {
            Menu {
                Button("Pick on Map…", systemImage: "mappin.and.ellipse") { isPicking = true }
                Button("Show on Map", systemImage: "map", action: showOnMap)
            } label: {
                Label("Pick on Map", systemImage: "mappin.and.ellipse")
            } primaryAction: {
                isPicking = true
            }
            .menuIndicator(.hidden)
        } else {
            Button("Pick on Map", systemImage: "mappin.and.ellipse") { isPicking = true }
        }
    }

    var body: some View {
        Group {
            if isPlaceProperty || isPicking || NotePlaceEditing.isPlace(property.value) {
                pickButton
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Pick on Map")
                    .popover(isPresented: $isPicking) {
                        PlacePicker(startingPlace: NotePlaceEditing.coordinate(in: property.value), framedPlaces: framedPlaces) { place in
                            commit(NotePlaceEditing.value(for: place, replacing: property.value, declaredType: declaredType))
                        }
                        .presentationCompactAdaptation(.sheet)
                        .laidOutAsAPanel()
                    }
                    .padding(.leading, 6)
            } else {
                // A view of no size, not none: SwiftUI starts no task on an empty view, so the place properties would
                // never be read.
                Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            }
        }
        .task(id: property.key) {
            let placeNames = await suggestions?.placePropertyNames?() ?? []
            isPlaceProperty = placeNames.contains { name in name.caseInsensitiveCompare(property.key) == .orderedSame }
        }
        .task(id: isPicking) {
            guard isPicking, NotePlaceEditing.coordinate(in: property.value) == nil else { return }
            framedPlaces = await suggestions?.placedCoordinates?() ?? []
        }

    }
}
