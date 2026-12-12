/**
 * File: NotesMapNewNotePin.swift
 * ------------------------------
 * Layer: UI
 * Description: The pin a new note starts from on the vault's and the sidebar's maps, and the card at the bottom of the
 *              map that names the note and makes it. The pin itself (dropped by a long press on iOS and iPadOS, by New
 *              Note Here in a right-click menu on the Mac or at the middle of the map) is drawn in NotesMapView.swift,
 *              among the MapKit code of the map.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI
import GraphiteCore

/// The new-note pin a map shows and how it is dropped.
struct NotesMapNewNotePin {
    /// The pin waiting for its note; nil shows none.
    let place: BaseCoordinate?
    /// Changes to drop the pin at the middle of the map.
    let centerRequest: Int
    /// Drops or moves the pin to a place.
    let drop: (BaseCoordinate) -> Void
}

/// The card at the bottom of the map while a new-note pin waits: the note's name, its place, Create and Cancel.
struct NewNoteAtPlaceCard: View {
    let place: BaseCoordinate
    /// Makes the note and returns nil, or returns why it was not made.
    let create: (String) async -> String?
    let cancel: () -> Void
    @State private var name = ""
    @State private var isCreating = false
    @State private var failureMessage: String?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(.tint)
                TextField("Note name", text: $name, prompt: Text(NewNoteNaming.untitledName))
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onSubmit(createNote)
                    .accessibilityIdentifier("NewNoteAtPlaceName")
                Button("Create", action: createNote).buttonStyle(.borderedProminent).disabled(isCreating)
                Button("Cancel", systemImage: "xmark", action: cancel).labelStyle(.iconOnly).buttonStyle(.borderless)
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

    private func createNote() {
        guard !isCreating else { return }
        isCreating = true
        failureMessage = nil
        Task {
            failureMessage = await create(name)
            isCreating = false
        }
    }
}

/// Holds the new-note pin of a map's screen and shows its card over the map.
struct NotesMapNewNoteCard: ViewModifier {
    @Binding var place: BaseCoordinate?
    let padding: CGFloat
    let create: (String, BaseCoordinate) async -> String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let place {
                NewNoteAtPlaceCard(place: place, create: { name in
                    let failure = await create(name, place)
                    if failure == nil { self.place = nil }
                    return failure
                }, cancel: { self.place = nil })
                .frame(maxWidth: 460)
                .padding(padding)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}
