/**
 * File: MapViews.swift
 * --------------------
 * Layer: UI
 * Description: The open note and the notes it links to, or that link to it, on a map in the right
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.10
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The open note and the notes it links to, or that link to it, on a map in the right
/// sidebar, as the local graph shows them as a graph.
struct LocalMapPanel: View {
    let session: MarkdownSession
    @Bindable var workspace: WorkspaceModel
    @Environment(\.accent) private var accent
    @Environment(\.deviceLocation) private var deviceLocation
    @State private var placedNotes: [PlacedNote]?
    @State private var vaultGraph: LinkGraph?
    @State private var fitRequest = 0
    @State private var locationControl = MapUserLocationControl()
    @State private var iconPickerRequest: NoteIconPickerRequest?
    /// The notes at the place whose card is shown, in its order.
    @State private var placeCardPaths: [VaultPath]?

    /// The open note's place and its linked notes' places.
    private var localNotes: [PlacedNote]? {
        guard let placedNotes, let vaultGraph else { return nil }
        let options = LocalGraphOptions(depth: 1, followsIncomingLinks: true, followsOutgoingLinks: true, showsNeighborLinks: false)
        let nearbyIdentifiers = Set(vaultGraph.neighborhood(of: session.path.rawValue, options: options).nodes.map(\.id)).union([session.path.rawValue])
        return placedNotes.filter { note in nearbyIdentifiers.contains(note.path.rawValue) }
    }

    var body: some View {
        // Found once per update: the neighborhood was searched twice, for the count and the map.
        let localNotes = localNotes
        VStack(spacing: 0) {
            header(placeCount: localNotes?.count)
            Divider()
            if let localNotes {
                if localNotes.isEmpty {
                    ContentUnavailableView("No Places", systemImage: "map",
                                           description: Text(workspace.isIndexUsable
                                                             ? "This note and the notes it links to have no coordinates property." : "Still reading the vault."))
                } else {
                    NotesMapView(notes: localNotes, title: { path in path.stem }, highlightedPath: session.path,
                                 accent: accent, open: { path in Task { await workspace.open(path) } }, fitRequest: fitRequest,
                                 locationControl: locationControl, deviceLocation: deviceLocation,
                                 chooseIcon: { path, icon in iconPickerRequest = NoteIconPickerRequest(currentIcon: icon, notePath: path) },
                                 showPlace: { paths in placeCardPaths = paths })
                    .mapLocationRefusalNotice(of: locationControl)
                    .modifier(NotesMapPlaceCardOverlay(paths: $placeCardPaths, padding: 8,
                                                       closingWhenChanged: [AnyHashable(session.path), AnyHashable(workspace.vaultStructureKey)],
                                                       open: { path in Task { await workspace.open(path) } }))
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: workspace.vaultStructureKey) {
            placedNotes = await workspace.placedNotes()
            vaultGraph = await workspace.vaultGraph()
        }
        .modifier(MapNoteIconPicker(request: $iconPickerRequest,
                                    setIcon: { icon, path in Task { await workspace.setIcon(icon, ofNoteAt: path) } },
                                    report: { error in workspace.errorMessage.report(error) }))
    }

    /// How many places the map shows, once read, and Show All.
    private func header(placeCount: Int?) -> some View {
        HStack {
            Text(placeCount.map { count in count == 1 ? "1 place" : "\(count.formatted()) places" } ?? " ")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Show All", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
                .help("Show All")
                .labelStyle(.iconOnly)
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.bottom, 6)
    }
}

/// Every note of the vault with a place, on one map.
struct VaultMapScreen: View {
    @Bindable var workspace: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.deviceLocation) private var deviceLocation
    @State private var searchText = ""
    @State private var placedNotes: [PlacedNote]?
    @State private var fitRequest = 0
    @State private var locationControl = MapUserLocationControl()
    @State private var iconPickerRequest: NoteIconPickerRequest?
    /// The notes at the place whose card is shown, in its order.
    @State private var placeCardPaths: [VaultPath]?

    private var shownNotes: [PlacedNote]? {
        guard let placedNotes else { return nil }
        guard !searchText.isEmpty else { return placedNotes }
        return placedNotes.filter { note in note.path.rawValue.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let shownNotes {
                    if shownNotes.isEmpty {
                        ContentUnavailableView(searchText.isEmpty ? "No Places" : "No Matches", systemImage: "map",
                                               description: Text(searchText.isEmpty
                                                                 ? "A note appears here once it has a coordinates property, "
                                                                   + "such as coordinates: [48.8566, 2.3522]."
                                                                 : "No placed note's path contains “\(searchText)”."))
                    } else {
                        NotesMapView(notes: shownNotes, title: { path in path.stem }, highlightedPath: workspace.selection,
                                     accent: accent, open: openFromTheMap,
                                     fitRequest: fitRequest, locationControl: locationControl, deviceLocation: deviceLocation,
                                     chooseIcon: { path, icon in iconPickerRequest = NoteIconPickerRequest(currentIcon: icon, notePath: path) },
                                     showPlace: { paths in placeCardPaths = paths })
                        .mapLocationRefusalNotice(of: locationControl)
                        .overlay(alignment: .bottomLeading) { notesCount(shownNotes.count) }
                        .modifier(NotesMapPlaceCardOverlay(paths: $placeCardPaths, padding: 12, closingWhenChanged: [AnyHashable(searchText)],
                                                           open: openFromTheMap))
                    }
                } else {
                    ProgressView("Reading places…")
                }
            }
            .navigationTitle("Map View")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $searchText, prompt: "Filter by path")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Show All", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
                }
            }
        }
        .task(id: workspace.vaultStructureKey) { placedNotes = await workspace.placedNotes() }
        .modifier(MapNoteIconPicker(request: $iconPickerRequest,
                                    setIcon: { icon, path in Task { await workspace.setIcon(icon, ofNoteAt: path) } },
                                    report: { error in workspace.errorMessage.report(error) }))
    }

    /// Opens a note chosen on the map, or on a place's card, in the window behind the map.
    private func openFromTheMap(_ path: VaultPath) {
        dismiss()
        Task { await workspace.open(path) }
    }

    /// How many notes the map shows; a place's card takes the bottom of the map instead while it is shown.
    @ViewBuilder private func notesCount(_ count: Int) -> some View {
        if placeCardPaths == nil {
            Text(count == 1 ? "1 note" : "\(count.formatted()) notes")
                .font(.caption).foregroundStyle(.secondary)
                .padding(8).background(.thinMaterial, in: Capsule()).padding(12)
        }
    }
}

/// The icon picker a note's marker opens on the vault's and the sidebar's maps: the icon chosen is written into that
/// note's `icon` property (`WorkspaceModel.setIcon(_:ofNoteAt:)`), and its marker draws it once the index has it.
private struct MapNoteIconPicker: ViewModifier {
    @Binding var request: NoteIconPickerRequest?
    let setIcon: (NoteIcon?, VaultPath) -> Void
    let report: (any Error) -> Void

    func body(content: Content) -> some View {
        content.modifier(NoteIconPickerPresentation(request: $request, setIcon: { icon in
            guard let notePath = request?.notePath else { return }
            setIcon(icon, notePath)
        }, report: report))
    }
}
