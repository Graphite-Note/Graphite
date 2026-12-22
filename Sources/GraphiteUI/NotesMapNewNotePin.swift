/**
 * File: NotesMapNewNotePin.swift
 * ------------------------------
 * Layer: UI
 * Description: The pin a new note starts from on the vault's, the sidebar's and a base's maps, and the card at the
 *              bottom of the map that names the note and makes it, with a field that finds a place by name and moves the
 *              pin and the map there. The pin itself (dropped by a long press on iOS and iPadOS, by New Note Here in a
 *              right-click menu on the Mac or at the middle of the map) is drawn in NotesMapView.swift, among the MapKit
 *              code of the map.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// The new-note pin a map shows and how it is dropped.
struct NotesMapNewNotePin {
    /// The pin waiting for its note; nil shows none.
    let place: BaseCoordinate?
    /// Changes to drop the pin at the middle of the map.
    let centerRequest: Int
    /// A place found by name, which the map shows once around the pin.
    var focus: PlaceSearchFocus? = nil
    /// Drops or moves the pin to a place.
    let drop: (BaseCoordinate) -> Void
}

/// The card at the bottom of the map while a new-note pin waits: a search for a place by name, the note's name, its
/// place, Create and Cancel.
struct NewNoteAtPlaceCard: View {
    let place: BaseCoordinate
    /// Makes the note and returns nil, or returns why it was not made.
    let create: (String) async -> String?
    /// Moves the pin to a place found by name.
    let movePin: (FoundPlace) -> Void
    let cancel: () -> Void
    @State private var name = ""
    /// The name of the place chosen last, which the next one replaces unless the person changed it.
    @State private var nameFilledIn: String?
    @State private var isCreating = false
    @State private var failureMessage: String?
    @State private var placeLookup = LatestPlaceLookup()
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaceSearchField(near: place, resultsEdge: .above, lookup: placeLookup) { result in
                name = Self.name(typed: name, filledIn: nameFilledIn, choosing: result.name)
                nameFilledIn = result.name
                movePin(result)
            }
            .zIndex(1)
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(.tint)
                TextField("Note name", text: $name, prompt: Text(NewNoteNaming.untitledName))
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onSubmit(createNote)
                    .accessibilityIdentifier("NewNoteAtPlaceName")
                Button("Create", action: createNote).buttonStyle(.borderedProminent).disabled(isCreating)
                Button("Cancel", systemImage: "xmark") {
                    placeLookup.cancel()
                    cancel()
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            Text(NotePlaceEditing.text(of: place)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .accessibilityLabel("Place \(NotePlaceEditing.text(of: place))")
            if let failureMessage {
                Label(failureMessage, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear { isNameFocused = true }
    }

    /// The note's name once the place called `placeName` is chosen: a name the person typed stays, and the name of the
    /// place chosen before gives way to the new one.
    static func name(typed: String, filledIn: String?, choosing placeName: String) -> String {
        typed.trimmingCharacters(in: .whitespaces).isEmpty || typed == filledIn ? placeName : typed
    }

    private static let placeNotFoundMessage = "The place chosen was not found, so no note was made yet."

    private func createNote() {
        guard !isCreating else { return }
        isCreating = true
        failureMessage = nil
        Task {
            // A place chosen in the search moves the pin and gives the name once Apple's Maps has answered.
            failureMessage = await placeLookup.waitForAnswer() ? await create(name) : Self.placeNotFoundMessage
            isCreating = false
        }
    }
}

/// Holds the new-note pin of a map's screen and shows its card over the map. A place found by name moves the pin and
/// sets `focus`, which the map's pin carries (`NotesMapNewNotePin.focus`) so the map shows it; the focus goes with the pin.
struct NotesMapNewNoteCard: ViewModifier {
    @Binding var place: BaseCoordinate?
    @Binding var focus: PlaceSearchFocus?
    let padding: CGFloat
    let create: (String, BaseCoordinate) async -> String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let place {
                NewNoteAtPlaceCard(place: place, create: { name in
                    // The pin as it is now: a place looked up meanwhile moved it, and Cancel took it away.
                    guard let currentPlace = self.place else { return nil }
                    let failure = await create(name, currentPlace)
                    if failure == nil { self.place = nil }
                    return failure
                }, movePin: { result in
                    self.place = result.place
                    focus = .showing(result.place, after: focus)
                }, cancel: { self.place = nil })
                .frame(maxWidth: 460)
                .padding(padding)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: place == nil) { _, hasNoPin in if hasNoPin { focus = nil } }
    }
}
