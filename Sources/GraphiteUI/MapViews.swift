/**
 * File: MapViews.swift
 * --------------------
 * Layer: UI
 * Description: The open note and the notes it links to, or that link to it, on a map in the right sidebar, and the
 *              vault's map of every placed note: its new-note pin with a search for a place by name, Pick on Map for a
 *              note, Show on Map, and a marker dragged to another place with Undo.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.19
 * Date: 30/12/2026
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
    @State private var newNotePlace: BaseCoordinate?
    @State private var newNoteCenterRequest = 0
    /// A place found by name in the new-note card, which the map shows.
    @State private var newNoteFocus: PlaceSearchFocus?
    @State private var placePickerRequest: PlacePickerRequest?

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
                    ContentUnavailableView {
                        Label("No Places", systemImage: "map")
                    } description: {
                        Text(workspace.indexScan.isIndexUsable
                            ? "This note and the notes it links to have no coordinates property." : "Still reading the vault.")
                    } actions: {
                        Button("Place This Note…", systemImage: "mappin.and.ellipse") {
                            placePickerRequest = PlacePickerRequest(notePath: session.path, startingPlace: nil)
                        }
                    }
                } else {
                    notesMap(localNotes)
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
                                    saveSticker: { sticker, path in Task { await workspace.saveStickerIcon(sticker, forNoteAt: path) } },
                                    report: { error in workspace.errorMessage.report(error) }))
        .modifier(MapNotePlacePicker(request: $placePickerRequest, placedNotes: placedNotes) { place, previousPlace, path in
            Task { await workspace.setPlace(place, movedFrom: previousPlace, ofNoteAt: path) }
        })
    }

    /// The map of the open note's and its links' places, with its new-note pin and cards.
    private func notesMap(_ localNotes: [PlacedNote]) -> some View {
        NotesMapView(notes: localNotes, title: { path in path.stem }, highlightedPath: session.path,
                     accent: accent, open: { path in Task { await workspace.open(path) } }, fitRequest: fitRequest,
                     locationControl: locationControl, deviceLocation: deviceLocation,
                     chooseIcon: { path, icon in iconPickerRequest = NoteIconPickerRequest(currentIcon: icon, notePath: path) },
                     showPlace: { paths in placeCardPaths = paths },
                     newNotePin: NotesMapNewNotePin(place: newNotePlace, centerRequest: newNoteCenterRequest, focus: newNoteFocus) { place in
                         placeCardPaths = nil
                         newNotePlace = place
                     },
                     movePin: { path, place in placePickerRequest = PlacePickerRequest(notePath: path, startingPlace: place) })
        .mapLocationRefusalNotice(of: locationControl)
        .modifier(NotesMapNewNoteCard(place: $newNotePlace, focus: $newNoteFocus, padding: 8) { name, place in
            await workspace.createNote(named: name, placedAt: place)
        })
        .modifier(NotesMapPlaceCardOverlay(paths: $placeCardPaths, isBottomTaken: newNotePlace != nil, padding: 8,
                                           closingWhenChanged: [AnyHashable(session.path), AnyHashable(workspace.vaultStructureKey)],
                                           open: { path in Task { await workspace.open(path) } }))
    }

    /// How many places the map shows, once read, and Show All.
    private func header(placeCount: Int?) -> some View {
        HStack {
            Text(placeCount.map { count in count == 1 ? "1 place" : "\(count.formatted()) places" } ?? " ")
                .foregroundStyle(.secondary)
            Spacer()
            if placeCount ?? 0 > 0 {
                Button("New Note Here", systemImage: "mappin.and.ellipse") { newNoteCenterRequest += 1 }
                    .help("New Note Here")
                    .labelStyle(.iconOnly)
            }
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
    /// On the Mac the map has a window of its own, which stays open beside the notes opened from it; elsewhere it covers the
    /// window, and goes as a note is opened.
    var isInWindowOfItsOwn = false
    /// The note Show on Map asked for, for a map in a window of its own; elsewhere `WorkspaceModel.mapFocusPath` holds it
    /// while the map covers the window.
    var focusPathInItsWindow: VaultPath?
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
    @State private var newNotePlace: BaseCoordinate?
    @State private var newNoteCenterRequest = 0
    /// A place found by name in the new-note card, which the map shows.
    @State private var newNoteFocus: PlaceSearchFocus?
    @State private var placePickerRequest: PlacePickerRequest?
    /// Whether the note asked for was looked for among the placed ones. Once is enough: one that loses its place while the map
    /// is open asks for none.
    @State private var hasLookedForFocusedNote = false
    /// The last marker dragged to another place, which the map's Undo bar and its window's Undo take back.
    @State private var pinMoveUndo = FileUndoModel()

    private var focusPath: VaultPath? { isInWindowOfItsOwn ? focusPathInItsWindow : workspace.mapFocusPath }

    private var shownNotes: [PlacedNote]? {
        guard let placedNotes else { return nil }
        guard !searchText.isEmpty else { return placedNotes }
        return placedNotes.filter { note in note.path.rawValue.containsSearchText(searchText) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let shownNotes {
                    if shownNotes.isEmpty, !searchText.isEmpty {
                        ContentUnavailableView("No Matches", systemImage: "map", description: Text("No placed note's path contains “\(searchText)”."))
                    } else {
                        notesMap(shownNotes)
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
                if !isInWindowOfItsOwn { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Note Here", systemImage: "mappin.and.ellipse") { newNoteCenterRequest += 1 }
                        .help("New Note Here")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Show All", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
                }
            }
        }
        .task(id: workspace.vaultStructureKey) {
            placedNotes = await workspace.placedNotes()
            placeTheFocusedNoteIfItHasNoPlace()
        }
        .onDisappear { workspace.mapFocusPath = nil }
        .modifier(MapNoteIconPicker(request: $iconPickerRequest,
                                    setIcon: { icon, path in Task { await workspace.setIcon(icon, ofNoteAt: path) } },
                                    saveSticker: { sticker, path in Task { await workspace.saveStickerIcon(sticker, forNoteAt: path) } },
                                    report: { error in workspace.errorMessage.report(error) }))
        .modifier(MapNotePlacePicker(request: $placePickerRequest, placedNotes: placedNotes) { place, previousPlace, path in
            Task { await workspace.setPlace(place, movedFrom: previousPlace, ofNoteAt: path) }
        })
    }

    /// The map of the vault's placed notes, with the hint over an empty one, its new-note pin and cards.
    private func notesMap(_ shownNotes: [PlacedNote]) -> some View {
        NotesMapView(notes: shownNotes, title: { path in path.stem }, highlightedPath: workspace.selection,
                     accent: accent, open: openFromTheMap,
                     fitRequest: fitRequest, locationControl: locationControl, deviceLocation: deviceLocation,
                     chooseIcon: { path, icon in iconPickerRequest = NoteIconPickerRequest(currentIcon: icon, notePath: path) },
                     showPlace: { paths in placeCardPaths = paths },
                     newNotePin: NotesMapNewNotePin(place: newNotePlace, centerRequest: newNoteCenterRequest, focus: newNoteFocus) { place in
                         placeCardPaths = nil
                         newNotePlace = place
                     },
                     movePin: { path, place in placePickerRequest = PlacePickerRequest(notePath: path, startingPlace: place) },
                     focusPath: focusPath,
                     dragPin: { path, previousPlace, place in
                         await workspace.movePlace(ofNoteAt: path, from: previousPlace, to: place, undo: pinMoveUndo)
                     })
        .mapLocationRefusalNotice(of: locationControl)
        .overlay(alignment: .top) { if shownNotes.isEmpty, newNotePlace == nil { NotesMapAddPlaceHint() } }
        .overlay(alignment: .bottomLeading) { if newNotePlace == nil, pinMoveUndo.offer == nil { notesCount(Set(shownNotes.map(\.path)).count) } }
        .modifier(NotesMapNewNoteCard(place: $newNotePlace, focus: $newNoteFocus, padding: 12) { name, place in
            let failure = await workspace.createNote(named: name, placedAt: place)
            if failure == nil { showTheNotes() }
            return failure
        })
        .modifier(NotesMapPlaceCardOverlay(paths: $placeCardPaths, isBottomTaken: newNotePlace != nil, padding: 12,
                                           closingWhenChanged: [AnyHashable(searchText)],
                                           open: openFromTheMap))
        .overlay(alignment: .bottom) { pinMoveUndoBar }
        .modifier(FileUndoWindowHistory(model: pinMoveUndo) { [workspace, pinMoveUndo] in await workspace.undoLastAction(of: pinMoveUndo) })
    }

    /// "Moved the pin of …" with Undo, for a few seconds after a marker is dragged, as the file list offers it.
    @ViewBuilder private var pinMoveUndoBar: some View {
        if pinMoveUndo.offer != nil {
            FileUndoBar(model: pinMoveUndo) { Task { await workspace.undoLastAction(of: pinMoveUndo) } }
                .padding(.vertical, 4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius))
                .padding(12)
                .frame(maxWidth: 480)
        }
    }

    /// Show on Map for a note with no place opens Pick on Map for it, once.
    private func placeTheFocusedNoteIfItHasNoPlace() {
        guard !hasLookedForFocusedNote, let focusPath, let placedNotes else { return }
        hasLookedForFocusedNote = true
        guard !placedNotes.contains(where: { note in note.path == focusPath }) else { return }
        placePickerRequest = PlacePickerRequest(notePath: focusPath, startingPlace: nil)
    }

    /// Opens a note chosen on the map, or on a place's card, in the window behind the map.
    private func openFromTheMap(_ path: VaultPath) {
        showTheNotes()
        Task { await workspace.open(path) }
    }

    /// Uncovers the window of notes, or brings it in front of the map's own window.
    private func showTheNotes() {
        if isInWindowOfItsOwn { workspace.openWindow.bringToFront?() } else { dismiss() }
    }

    /// Apple's Maps mark and its Legal link stand in the map's lower left corner, where the count covered them.
    private static let roomAboveTheMapsMark: CGFloat = 20

    /// How many notes the map shows; a place's card takes the bottom of the map instead while it is shown.
    @ViewBuilder private func notesCount(_ count: Int) -> some View {
        if placeCardPaths == nil {
            Text(count == 1 ? "1 note" : "\(count.formatted()) notes")
                .font(.caption).foregroundStyle(.secondary)
                .padding(8).background(.thinMaterial, in: Capsule())
                .padding(12).padding(.bottom, Self.roomAboveTheMapsMark)
        }
    }
}

/// The icon picker a note's marker opens on the vault's and the sidebar's maps: the icon chosen is written into that
/// note's `icon` property (`WorkspaceModel.setIcon(_:ofNoteAt:)`), and its marker draws it once the index has it.
private struct MapNoteIconPicker: ViewModifier {
    @Binding var request: NoteIconPickerRequest?
    let setIcon: (NoteIcon?, VaultPath) -> Void
    /// Saves a Genmoji, sticker or Memoji as that note's picture icon.
    let saveSticker: (StickerPicture, VaultPath) -> Void
    let report: (any Error) -> Void

    func body(content: Content) -> some View {
        content.modifier(NoteIconPickerPresentation(request: $request, setIcon: { icon in
            guard let notePath = request?.notePath else { return }
            setIcon(icon, notePath)
        }, saveSticker: { sticker, shownRequest in
            guard let notePath = shownRequest.notePath else { return }
            saveSticker(sticker, notePath)
        }, report: report))
    }
}

/// Pick on Map for a note of the vault's or the sidebar's map (Move Pin, Place This Note): the place chosen is written into
/// that note (`WorkspaceModel.setPlace(_:movedFrom:ofNoteAt:)`), framing the vault's placed notes when the note has no place.
private struct MapNotePlacePicker: ViewModifier {
    @Binding var request: PlacePickerRequest?
    let placedNotes: [PlacedNote]?
    /// The place chosen, the one it replaces, and the note.
    let setPlace: (BaseCoordinate, BaseCoordinate?, VaultPath) -> Void

    func body(content: Content) -> some View {
        content.modifier(PlacePickerPresentation(request: $request, framedPlaces: (placedNotes ?? []).map(\.coordinate)) { place, request in
            guard let notePath = request.notePath else { return }
            setPlace(place, request.startingPlace, notePath)
        })
    }
}

/// The line over an empty vault map saying how to give a note a place.
struct NotesMapAddPlaceHint: View {
    #if canImport(UIKit)
    static let text = "No note has a place yet. Touch and hold the map to make a note there."
    #else
    static let text = "No note has a place yet. Right-click the map to make a note there."
    #endif

    var body: some View {
        Text(Self.text)
            .font(.callout).multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .padding(12)
    }
}
