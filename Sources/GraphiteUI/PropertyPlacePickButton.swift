/**
 * File: PropertyPlacePickButton.swift
 * -----------------------------------
 * Layer: UI
 * Description: Pick on Map after a place property's value in the Properties panel: shown for the properties the vault
 *              places notes by and for any value that reads as a place, it opens the picker and writes the place chosen
 *              in the form the value has.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI
import GraphiteCore

/// The Pick on Map button of one property row; nothing for a property that is not a place.
struct PropertyPlacePickButton: View {
    let property: NoteProperty
    let declaredType: PropertyType?
    let suggestions: PropertySuggestionLookup?
    let commit: (PropertyValue) -> Void
    /// The property is one the vault places notes by (`PlacedNote.propertyNames`).
    @State private var isPlaceProperty = false
    @State private var isPicking = false

    var body: some View {
        Group {
            if isPlaceProperty || NotePlaceEditing.isPlace(property.value) {
                Button("Pick on Map", systemImage: "mappin.and.ellipse") { isPicking = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Pick on Map")
                    .popover(isPresented: $isPicking) {
                        PlacePicker(startingPlace: NotePlaceEditing.coordinate(in: property.value), framedPlaces: []) { place in
                            commit(NotePlaceEditing.value(for: place, replacing: property.value, declaredType: declaredType))
                        }
                        .presentationCompactAdaptation(.sheet)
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
    }
}
