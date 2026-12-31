/**
 * File: NotesMapView.swift
 * ------------------------
 * Layer: UI
 * Description: Notes on MapKit's map view, each marker drawing its note's icon and offering Open Note, Icon…, Move Pin…,
 *              Copy Coordinates and Open in Maps in its context menu, grouped into numbered markers as the map zooms out,
 *              with MapKit's own location control while the device's location is available. Notes at one place open a
 *              card that pages through them. A marker can be dragged to another place (MapKit's dragging on the Mac,
 *              MapMarkerDragging on iOS); Show on Map opens the map centred on one note. The new-note pin follows a place
 *              found by name in its card, and the map centres on it.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.11
 * Date: 31/12/2026
 */

import SwiftUI
import MapKit
import GraphiteCore
import GraphiteApple

/// Notes on Apple's map, drawn by MapKit's own map view rather than SwiftUI's `Map`: nearby
/// notes gather into one numbered marker as the map zooms out, which keeps thousands of
/// places legible and the map smooth, and each marker shows its note's name when there is
/// room. Choosing a note opens it; choosing a group zooms in on its notes. A marker draws its note's icon, and its
/// context menu changes it. Notes at one place (`MapPlaceGrouping`), which no zoom parts, show their card instead
/// (`showPlace`): choosing their group, or any one of them, such as the highlighted note drawn apart from the group.
@MainActor
struct NotesMapView {
    let notes: [PlacedNote]
    let title: (VaultPath) -> String
    /// The note drawn in the accent color, such as the one a local map is beside.
    let highlightedPath: VaultPath?
    let accent: Color
    let open: (VaultPath) -> Void
    /// Changes to place the camera around every note again.
    let fitRequest: Int
    /// What the location control decided, for the notice the map's screen shows.
    let locationControl: MapUserLocationControl
    /// Nil shows no location control.
    let deviceLocation: (any DeviceLocation)?
    /// Opens the icon picker for a note, from its marker's context menu; nil offers no menu.
    var chooseIcon: ((VaultPath, NoteIcon?) -> Void)? = nil
    /// Shows the card of several notes at one place, in the order it pages through them; nil zooms in on them instead.
    var showPlace: (([VaultPath]) -> Void)? = nil
    /// The pin a new note starts from, dropped by a long press, a right-click or New Note Here; nil makes no notes.
    var newNotePin: NotesMapNewNotePin? = nil
    /// Opens Pick on Map for a note, from its marker's Move Pin; nil offers no Move Pin.
    var movePin: ((VaultPath, BaseCoordinate) -> Void)? = nil
    /// The note the map first opens centred on (Show on Map), on all its places when it has several, instead of framing
    /// every note; Show All frames them all.
    var focusPath: VaultPath? = nil
    /// A note's marker was dragged from one place to another: writes the new place and tells whether it is written, else
    /// the marker goes back. Nil keeps the markers where they are.
    var dragPin: ((_ path: VaultPath, _ from: BaseCoordinate, _ to: BaseCoordinate) async -> Bool)? = nil

    private static let noteReuseIdentifier = "PlacedNote"
    private static let groupReuseIdentifier = "PlacedNoteGroup"
    private static let clusteringIdentifier = "PlacedNotes"
    /// The open note and the other notes at its place, which group only with each other: one pin in the accent color
    /// with their count, never hidden in a wider group.
    private static let highlightedPlaceClusteringIdentifier = "HighlightedNotePlace"
    /// How much of the map a single note shows around it, in meters.
    private static let singleNoteSpan: CLLocationDistance = 5_000
    /// Room left between the notes and the map's edges, so markers and their names are not
    /// cut off: a marker is drawn above its point, with its name below.
    private static let framingInsets = PlatformEdgeInsets(top: 56, left: 40, bottom: 40, right: 40)

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: NotesMapView
        var shownNotes: [PlacedNote] = []
        var placedFitRequest: Int?
        /// The pin a new note starts from.
        let newNotePinController = MapNewNotePinController()
        #if canImport(UIKit)
        let markerDragging = MapMarkerDragging()
        #else
        /// Where the marker being dragged was, which MapKit moves as the mouse does.
        var dragStartPlace: CLLocationCoordinate2D?
        #endif
        /// The highlight and accent the markers were last styled for.
        var styledAppearance: (highlightedPath: VaultPath?, accent: Color)?
        /// The markers at each marker's place, for the places of more than one, in the order of their notes' titles.
        var notesAtPlace: [PlacedNote.Identifier: [PlacedNote.Identifier]] = [:]
        /// One glyph image per symbol, shared by every marker that draws it.
        private var glyphImages: [String: PlatformMapImage] = [:]
        private static let maximumGlyphImages = 512

        init(parent: NotesMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let group = annotation as? MKClusterAnnotation {
                let groupView = mapView.dequeueReusableAnnotationView(withIdentifier: NotesMapView.groupReuseIdentifier) as? MapGroupMarkerView
                    ?? MapGroupMarkerView(annotation: group, reuseIdentifier: NotesMapView.groupReuseIdentifier)
                groupView.annotation = group
                groupView.markerTintColor = platformColor(parent.accent)
                groupView.glyphText = group.memberAnnotations.count.formatted()
                let holdsTheHighlightedNote = group.memberAnnotations.contains { member in
                    (member as? PlacedNoteAnnotation)?.path == parent.highlightedPath
                }
                groupView.displayPriority = holdsTheHighlightedNote ? .required : .defaultHigh
                return groupView
            }
            if let newNotePin = annotation as? NewNotePinAnnotation { return newNotePinController.pinView(on: mapView, for: newNotePin) }
            guard let note = annotation as? PlacedNoteAnnotation else { return nil }
            let noteView = mapView.dequeueReusableAnnotationView(withIdentifier: NotesMapView.noteReuseIdentifier) as? PlacedNoteMarkerView
                ?? PlacedNoteMarkerView(annotation: note, reuseIdentifier: NotesMapView.noteReuseIdentifier)
            noteView.annotation = note
            noteView.clusteringIdentifier = NotesMapView.clusteringIdentifier
            noteView.titleVisibility = .adaptive
            #if canImport(UIKit)
            markerDragging.allowDragging(of: noteView)
            #else
            noteView.isDraggable = parent.dragPin != nil
            #endif
            noteView.menuActions = parent.chooseIcon.map { chooseIcon in
                PlacedNoteMenuActions(open: { [weak self] path in self?.parent.open(path) }, chooseIcon: chooseIcon, movePin: parent.movePin)
            }
            style(noteView, for: note)
            return noteView
        }

        func mapView(_ mapView: MKMapView, didSelect annotationView: MKAnnotationView) {
            guard let annotation = annotationView.annotation, !(annotation is NewNotePinAnnotation) else { return }
            mapView.deselectAnnotation(annotation, animated: false)
            if let group = annotation as? MKClusterAnnotation {
                if let showPlace = parent.showPlace, let placeNotes = notesAtOnePlace(in: group) {
                    showPlace(placeNotes)
                } else {
                    mapView.showAnnotations(group.memberAnnotations, animated: true)
                }
            } else if let note = annotation as? PlacedNoteAnnotation {
                if let showPlace = parent.showPlace, let placeNotes = notesAtPlace[note.identifier] {
                    showPlace(Self.notes(of: placeNotes))
                } else {
                    parent.open(note.path)
                }
            }
        }

        /// The notes of a group that no zoom can part, with any other note at that place, such as the highlighted one,
        /// which is never grouped; nil for a group spread wider, which zooming in parts.
        func notesAtOnePlace(in group: MKClusterAnnotation) -> [VaultPath]? {
            let members = group.memberAnnotations.compactMap { annotation in annotation as? PlacedNoteAnnotation }
            guard let first = members.first,
                  MapPlaceGrouping.areAtOnePlace(members.compactMap { member in BaseCoordinate(member.coordinate) }) else { return nil }
            return Self.notes(of: notesAtPlace[first.identifier] ?? members.map(\.identifier))
        }

        /// The notes the markers of a place stand for, each once: two places of one note can lie within a few metres.
        private static func notes(of markers: [PlacedNote.Identifier]) -> [VaultPath] {
            var listedPaths: Set<VaultPath> = []
            return markers.map(\.path).filter { path in listedPaths.insert(path).inserted }
        }

        /// Files the notes by place, for the places of more than one note.
        func groupNotesByPlace(_ notes: [PlacedNote], title: (VaultPath) -> String) {
            notesAtPlace = [:]
            for placeNotes in MapPlaceGrouping.groups(of: notes, coordinate: \.coordinate) where placeNotes.count > 1 {
                let markers = placeNotes.map(\.id).sorted { leftMarker, rightMarker in
                    title(leftMarker.path).localizedStandardCompare(title(rightMarker.path)) == .orderedAscending
                }
                for marker in markers { notesAtPlace[marker] = markers }
            }
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            MapUserTracking.trackingModeChanged(on: mapView, to: mode, control: parent.locationControl, location: parent.deviceLocation)
        }

        /// The open note stands out, and is never hidden in a group. Alone at its place it is its own pin; sharing its
        /// place, it groups with the notes there only, so their pin shows their count rather than the open note's pin
        /// covering theirs.
        func style(_ noteView: MKMarkerAnnotationView, for note: PlacedNoteAnnotation) {
            let isHighlighted = note.path == parent.highlightedPath
            let isAtTheHighlightedPlace = notesAtPlace[note.identifier]?.contains { marker in marker.path == parent.highlightedPath } ?? false
            noteView.markerTintColor = isHighlighted ? platformColor(parent.accent) : PlatformMapColor.systemGray
            noteView.displayPriority = isHighlighted || isAtTheHighlightedPlace ? .required : .defaultHigh
            noteView.clusteringIdentifier = isAtTheHighlightedPlace ? NotesMapView.highlightedPlaceClusteringIdentifier
                : isHighlighted ? nil : NotesMapView.clusteringIdentifier
            switch MapMarkerGlyph(icon: note.icon) {
            case .symbol(let systemName)?:
                noteView.glyphText = nil
                noteView.glyphImage = glyphImage(systemName: systemName)
            case .emoji(let emoji)?:
                noteView.glyphImage = nil
                noteView.glyphText = emoji
            case nil:
                noteView.glyphText = nil
                noteView.glyphImage = Self.noteGlyph
            }
        }

        private func glyphImage(systemName: String) -> PlatformMapImage? {
            if let image = glyphImages[systemName] { return image }
            #if canImport(UIKit)
            let image = UIImage(systemName: systemName)
            #else
            let image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)
            #endif
            if glyphImages.count >= Self.maximumGlyphImages { glyphImages.removeAll(keepingCapacity: true) }
            glyphImages[systemName] = image
            return image
        }

        /// Takes the markers of notes no longer shown off the map and adds those of new ones, as a letter in the filter
        /// asks for. The markers in both stay: building thousands of them again held the main thread at each letter.
        func exchangeMarkers(on mapView: MKMapView, for notes: [PlacedNote], title: (VaultPath) -> String) {
            var notesToAdd = Dictionary(notes.map { note in (note.id, note) }, uniquingKeysWith: { first, _ in first })
            var keptMarkers: [PlacedNoteAnnotation] = []
            var leavingMarkers: [PlacedNoteAnnotation] = []
            for case let marker as PlacedNoteAnnotation in mapView.annotations {
                if let note = notesToAdd[marker.identifier], BaseCoordinate(marker.coordinate) == note.coordinate {
                    notesToAdd[marker.identifier] = nil
                    keptMarkers.append(marker)
                } else {
                    leavingMarkers.append(marker)
                }
            }
            mapView.removeAnnotations(leavingMarkers)
            // Filed by place first: each marker's grouping depends on whether it shares the open note's place.
            let previousPlace = markersAtTheHighlightedPlace()
            groupNotesByPlace(notes, title: title)
            if markersAtTheHighlightedPlace() != previousPlace {
                for marker in keptMarkers {
                    guard let noteView = mapView.view(for: marker) as? MKMarkerAnnotationView else { continue }
                    style(noteView, for: marker)
                }
            }
            updateIcons(on: mapView, to: notes)
            let markersToAdd = notes.filter { note in notesToAdd.removeValue(forKey: note.id) != nil }
            mapView.addAnnotations(markersToAdd.map { note in PlacedNoteAnnotation(note: note, title: title(note.path)) })
        }

        /// The markers that share the highlighted note's places, which are grouped apart from the others.
        private func markersAtTheHighlightedPlace() -> Set<PlacedNote.Identifier> {
            Set(notesAtPlace.values.filter { markers in markers.contains { marker in marker.path == parent.highlightedPath } }.joined())
        }

        /// Moves the markers of notes whose place changed, such as a dragged marker's note once its file has the new place
        /// or that move's Undo, instead of building every marker of the map again for one moved note. Only for the same
        /// notes in the same order, with no place's group changed; returns false otherwise, and the markers are built again.
        func moveMarkersInPlace(on mapView: MKMapView, to notes: [PlacedNote], title: (VaultPath) -> String) -> Bool {
            guard shownNotes.map(\.id) == notes.map(\.id) else { return false }
            let previousGroups = notesAtPlace
            groupNotesByPlace(notes, title: title)
            guard notesAtPlace == previousGroups else { return false }
            let placesByMarker = Dictionary(notes.map { note in (note.id, note.coordinate) }, uniquingKeysWith: { first, _ in first })
            for case let note as PlacedNoteAnnotation in mapView.annotations {
                guard let place = placesByMarker[note.identifier], BaseCoordinate(note.coordinate) != place else { continue }
                note.coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            }
            updateIcons(on: mapView, to: notes)
            return true
        }

        /// Gives the markers on the map their notes' new icons, when only icons changed: the notes stay where they
        /// are, grouped as they were, and the camera stays where it is.
        func updateIcons(on mapView: MKMapView, to notes: [PlacedNote]) {
            let iconsByPath = Dictionary(notes.map { note in (note.path, note.icon) }, uniquingKeysWith: { first, _ in first })
            for case let note as PlacedNoteAnnotation in mapView.annotations {
                let newIcon = iconsByPath[note.path] ?? nil
                guard note.icon != newIcon else { continue }
                note.icon = newIcon
                if let noteView = mapView.view(for: note) as? MKMarkerAnnotationView { style(noteView, for: note) }
            }
        }

        /// One image for every marker, rather than one made for each marker on each update.
        #if canImport(UIKit)
        private static let noteGlyph = UIImage(systemName: "doc.text")
        #else
        private static let noteGlyph = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        #endif

        private func platformColor(_ color: Color) -> PlatformMapColor { PlatformMapColor(color) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private func makeMapView(context: Context) -> BaseLaidOutMapView {
        let mapView = BaseLaidOutMapView()
        mapView.delegate = context.coordinator
        let coordinator = context.coordinator
        mapView.didLayOut = { [weak mapView, weak coordinator] in
            guard let mapView, let coordinator else { return }
            coordinator.parent.placeCamera(on: mapView, coordinator: coordinator)
        }
        mapView.showsCompass = true
        #if canImport(UIKit)
        mapView.showsScale = true
        #endif
        MapUserTracking.offerControl(on: mapView, isOffered: deviceLocation != nil)
        context.coordinator.newNotePinController.addGesture(to: mapView)
        #if canImport(UIKit)
        coordinator.allowMarkerDrops(on: mapView)
        #endif
        return mapView
    }

    private func update(_ mapView: BaseLaidOutMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        MapUserTracking.offerControl(on: mapView, isOffered: deviceLocation != nil)
        if coordinator.shownNotes != notes, PlacedNote.samePlaces(coordinator.shownNotes, notes) {
            coordinator.updateIcons(on: mapView, to: notes)
            coordinator.shownNotes = notes
        } else if coordinator.shownNotes != notes, coordinator.moveMarkersInPlace(on: mapView, to: notes, title: title) {
            coordinator.shownNotes = notes
        } else if coordinator.shownNotes != notes {
            coordinator.exchangeMarkers(on: mapView, for: notes, title: title)
            // Other notes, such as another note's neighbors or a new filter, are framed again; the same notes with places
            // regrouped keep the camera where the person put it.
            if Set(coordinator.shownNotes.map(\.path)) != Set(notes.map(\.path)) { coordinator.placedFitRequest = nil }
            coordinator.shownNotes = notes
        }
        // The markers shown are styled again only when what they show changes: each update
        // of the view around the map restyled thousands of them, and changing a marker's
        // grouping made MapKit group the notes again.
        if coordinator.styledAppearance?.highlightedPath != highlightedPath || coordinator.styledAppearance?.accent != accent {
            coordinator.styledAppearance = (highlightedPath, accent)
            for annotation in mapView.annotations {
                guard let note = annotation as? PlacedNoteAnnotation, let noteView = mapView.view(for: note) as? MKMarkerAnnotationView else { continue }
                coordinator.style(noteView, for: note)
            }
        }
        placeCamera(on: mapView, coordinator: coordinator)
        coordinator.newNotePinController.show(newNotePin, accent: accent, on: mapView)
    }

    /// Frames every note once the map has a size, again on each request (Show All, which also
    /// stops following the person), and leaves the camera where the person put it otherwise.
    fileprivate func placeCamera(on mapView: MKMapView, coordinator: Coordinator) {
        guard mapView.bounds.width > 0, mapView.bounds.height > 0, coordinator.placedFitRequest != fitRequest else { return }
        let noteAnnotations = mapView.annotations.filter { annotation in annotation is PlacedNoteAnnotation }
        guard !noteAnnotations.isEmpty else { return }
        MapUserTracking.stopFollowingThePerson(on: mapView)
        let focusedPlaces = coordinator.placedFitRequest == nil
            ? noteAnnotations.filter { annotation in (annotation as? PlacedNoteAnnotation)?.path == focusPath } : []
        let framedPlaces = focusedPlaces.isEmpty ? noteAnnotations : focusedPlaces
        if framedPlaces.count == 1, let onlyPlace = framedPlaces.first {
            mapView.setRegion(MKCoordinateRegion(center: onlyPlace.coordinate, latitudinalMeters: Self.singleNoteSpan,
                                                 longitudinalMeters: Self.singleNoteSpan), animated: false)
        } else {
            let notesRectangle = MKMapRect(framing: framedPlaces.map(\.coordinate), smallestSpan: Self.singleNoteSpan)
            mapView.setVisibleMapRect(notesRectangle, edgePadding: Self.framingInsets, animated: false)
        }
        coordinator.placedFitRequest = fitRequest
    }
}

extension MKMapRect {
    /// The narrowest rectangle around every place, null without one: it leaves out the widest stretch of the globe without a
    /// place, so places on both sides of the 180th meridian (Fiji and Samoa) are framed across it.
    /// - Parameter smallestSpan: The least width and height, in meters: MapKit zooms in as far as it goes on a rectangle
    ///   without a size, such as one of several notes at one place.
    init(framing coordinates: [CLLocationCoordinate2D], smallestSpan: CLLocationDistance = 0) {
        let points = coordinates.map(MKMapPoint.init)
        let horizontals = points.map(\.x).sorted(), verticals = points.map(\.y)
        guard var west = horizontals.first, var east = horizontals.last, let north = verticals.min(), let south = verticals.max() else {
            self = .null
            return
        }
        let worldWidth = MKMapSize.world.width
        for (gapStart, gapEnd) in zip(horizontals, horizontals.dropFirst()) where gapStart + worldWidth - gapEnd < east - west {
            (west, east) = (gapEnd, gapStart + worldWidth)
        }
        let framed = MKMapRect(x: west, y: north, width: east - west, height: south - north)
        let smallest = MKMapPointsPerMeterAtLatitude(coordinates[0].latitude) * smallestSpan
        self = framed.insetBy(dx: -max(0, smallest - framed.width) / 2, dy: -max(0, smallest - framed.height) / 2)
    }
}

extension BaseCoordinate {
    /// The place of a map's point.
    init?(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

extension PlacedNote {
    /// Whether two lists place the same notes at the same places in the same order, whatever their icons.
    static func samePlaces(_ leftNotes: [PlacedNote], _ rightNotes: [PlacedNote]) -> Bool {
        leftNotes.count == rightNotes.count && zip(leftNotes, rightNotes).allSatisfy { leftNote, rightNote in
            leftNote.id == rightNote.id && leftNote.coordinate == rightNote.coordinate
        }
    }
}

#if canImport(UIKit)
typealias PlatformMapImage = UIImage
typealias PlatformMapColor = UIColor
typealias PlatformEdgeInsets = UIEdgeInsets
extension NotesMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateUIView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#else
typealias PlatformMapImage = NSImage
typealias PlatformMapColor = NSColor
typealias PlatformEdgeInsets = NSEdgeInsets
extension NotesMapView: NSViewRepresentable {
    func makeNSView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateNSView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#endif

// MARK: A note's marker and its context menu

/// What a note marker's context menu does.
struct PlacedNoteMenuActions {
    let open: (VaultPath) -> Void
    /// Opens the icon picker for the note, starting from its icon.
    let chooseIcon: (VaultPath, NoteIcon?) -> Void
    /// Opens Pick on Map from the note's place; nil offers no Move Pin.
    let movePin: ((VaultPath, BaseCoordinate) -> Void)?
}

/// One note on the map, or one of its places when it has several. Its icon changes in place when the note's does, so the map is neither filled again nor framed
/// again for it.
final class PlacedNoteAnnotation: NSObject, MKAnnotation {
    let identifier: PlacedNote.Identifier
    var path: VaultPath { identifier.path }
    /// Moved by a drag, which the map shows before the note's file has the new place.
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let title: String?
    var icon: NoteIcon?

    init(note: PlacedNote, title: String) {
        identifier = note.id
        coordinate = CLLocationCoordinate2D(latitude: note.coordinate.latitude, longitude: note.coordinate.longitude)
        self.title = title
        icon = note.icon
    }
}

/// MapKit's marker for a note, which also offers its note's actions in a context menu, as a file's row does.
final class PlacedNoteMarkerView: MKMarkerAnnotationView {
    /// Nil offers no menu.
    #if canImport(UIKit)
    var menuActions: PlacedNoteMenuActions? {
        didSet { describeActionsForAccessibility() }
    }
    #else
    var menuActions: PlacedNoteMenuActions?
    #endif

    private var note: PlacedNoteAnnotation? { annotation as? PlacedNoteAnnotation }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        #if canImport(UIKit)
        addInteraction(UIContextMenuInteraction(delegate: self))
        #endif
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func openNote() {
        guard let note, let menuActions else { return }
        menuActions.open(note.path)
    }

    func chooseIcon() {
        guard let note, let menuActions else { return }
        menuActions.chooseIcon(note.path, note.icon)
    }

    func movePin() {
        guard let note, let movePin = menuActions?.movePin, let place = BaseCoordinate(note.coordinate) else { return }
        movePin(note.path, place)
    }

    /// Puts the note's place on the pasteboard as `latitude, longitude`, as a place property writes it as text.
    func copyCoordinates() {
        guard let note, let place = BaseCoordinate(note.coordinate) else { return }
        let text = NotePlaceEditing.text(of: place)
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// Opens Apple's Maps at the note's place, under the note's name.
    func openInMaps() {
        guard let note else { return }
        let mapItem = MKMapItem(location: CLLocation(latitude: note.coordinate.latitude, longitude: note.coordinate.longitude), address: nil)
        mapItem.name = note.title
        mapItem.openInMaps()
    }

    /// One entry of the marker's menu, which the context menu and VoiceOver's actions both list.
    struct MenuEntry {
        let title: String
        let systemImage: String
        let run: (PlacedNoteMarkerView) -> Void
    }

    /// The menu's entries, in order; none without menu actions.
    var menuEntries: [MenuEntry] {
        guard let menuActions, note != nil else { return [] }
        var entries = [MenuEntry(title: "Open Note", systemImage: "arrow.up.forward.square") { marker in marker.openNote() },
                       MenuEntry(title: "Icon…", systemImage: "face.smiling") { marker in marker.chooseIcon() }]
        if menuActions.movePin != nil {
            entries.append(MenuEntry(title: "Move Pin…", systemImage: "mappin.and.ellipse") { marker in marker.movePin() })
        }
        entries.append(MenuEntry(title: "Copy Coordinates", systemImage: "doc.on.doc") { marker in marker.copyCoordinates() })
        entries.append(MenuEntry(title: "Open in Maps", systemImage: "map") { marker in marker.openInMaps() })
        return entries
    }

    #if canImport(UIKit)
    /// VoiceOver offers the menu's actions on the marker itself, but Open Note, which activating the marker does.
    private func describeActionsForAccessibility() {
        let entries = menuEntries.dropFirst()
        accessibilityCustomActions = entries.isEmpty ? nil : entries.map { entry in
            UIAccessibilityCustomAction(name: entry.title) { [weak self] _ in
                guard let self else { return false }
                entry.run(self)
                return true
            }
        }
    }
    #else
    // MapKit's marker has no action for VoiceOver on the Mac: its press chooses the note, and its actions are the menu's.
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool { chooseOnItsMap() }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        menuEntries.dropFirst().map { entry in
            NSAccessibilityCustomAction(name: entry.title) { [weak self] in
                guard let self else { return false }
                entry.run(self)
                return true
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let entries = menuEntries
        guard !entries.isEmpty else { return super.menu(for: event) }
        let menu = NSMenu()
        for (position, entry) in entries.enumerated() {
            let item = NSMenuItem(title: entry.title, action: #selector(runMenuEntry(_:)), keyEquivalent: "")
            item.target = self
            item.tag = position
            menu.addItem(item)
        }
        return menu
    }

    // Not named perform(_:), which is NSObject's performSelector: and never reaches a menu's action.
    @objc private func runMenuEntry(_ sender: NSMenuItem) {
        let entries = menuEntries
        guard entries.indices.contains(sender.tag) else { return }
        entries[sender.tag].run(self)
    }
    #endif
}

#if canImport(UIKit)
extension PlacedNoteMarkerView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard !menuEntries.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let children = (self?.menuEntries ?? []).map { entry in
                UIAction(title: entry.title, image: UIImage(systemName: entry.systemImage)) { _ in
                    if let self { entry.run(self) }
                }
            }
            return UIMenu(children: children)
        }
    }
}
#endif

// MARK: The new-note pin (NotesMapNewNotePin)

/// The pin waiting for its note.
final class NewNotePinAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let title: String? = "New Note"

    init(coordinate: CLLocationCoordinate2D) { self.coordinate = coordinate }
}

extension NotesMapView.Coordinator {
    func mapView(_ mapView: MKMapView, annotationView view: MKAnnotationView, didChange newState: MKAnnotationView.DragState,
                 fromOldState oldState: MKAnnotationView.DragState) {
        if newNotePinController.dragStateChanged(of: view, to: newState) { return }
        #if !canImport(UIKit)
        guard let note = view.annotation as? PlacedNoteAnnotation else { return }
        switch newState {
        case .starting: dragStartPlace = note.coordinate
        case .ending, .canceling:
            view.dragState = .none
            if let dragStartPlace, newState == .ending { markerWasMoved(note, from: dragStartPlace) }
            dragStartPlace = nil
        default: break
        }
        #endif
    }

    /// Tells the map's owner that a note's marker now stands at another place.
    func markerWasMoved(_ note: PlacedNoteAnnotation, from previousCoordinate: CLLocationCoordinate2D) {
        guard let dragPin = parent.dragPin, let previousPlace = BaseCoordinate(previousCoordinate), let place = BaseCoordinate(note.coordinate),
              previousPlace != place else { return }
        Task {
            guard await !dragPin(note.path, previousPlace, place), BaseCoordinate(note.coordinate) == place else { return }
            note.coordinate = previousCoordinate
        }
    }

    #if canImport(UIKit)
    /// A marker lifted by a touch and hold can be let go anywhere on the map, which moves it there.
    func allowMarkerDrops(on mapView: MKMapView) {
        markerDragging.noteOfMarker = { [weak self] markerView in
            guard self?.parent.dragPin != nil else { return nil }
            return ((markerView as? MKAnnotationView)?.annotation as? PlacedNoteAnnotation)?.identifier
        }
        markerDragging.tipOfMarker = { [weak mapView] markerView in
            guard let mapView, let note = (markerView as? MKAnnotationView)?.annotation else { return nil }
            return mapView.convert(note.coordinate, toPointTo: mapView)
        }
        markerDragging.drop = { [weak self, weak mapView] identifier, tip in
            guard let self, let mapView,
                  let note = mapView.annotations.lazy.compactMap({ annotation in annotation as? PlacedNoteAnnotation })
                      .first(where: { annotation in annotation.identifier == identifier })
            else { return }
            let previousCoordinate = note.coordinate
            note.coordinate = mapView.convert(tip, toCoordinateFrom: mapView)
            markerWasMoved(note, from: previousCoordinate)
        }
        markerDragging.acceptDrops(on: mapView)
    }
    #endif
}

/// The new-note pin of a MapKit map view (`NotesMapNewNotePin`): a long press (iOS) or a right-click's New Note Here
/// (Mac) away from a marker drops it where it was asked for, it can be dragged, and it follows the pin its owner holds.
/// The notes maps and a base's tiled map share it.
@MainActor
final class MapNewNotePinController: NSObject {
    static let reuseIdentifier = "NewNotePin"
    /// The pin the map's owner holds; nil makes no notes.
    var newNotePin: NotesMapNewNotePin?
    var accent: Color = .accentColor
    /// The center request last answered (`NotesMapNewNotePin.centerRequest`).
    private var placedCenterRequest: Int?
    /// The place found by name last shown (`NotesMapNewNotePin.focus`).
    private var shownFocus: PlaceSearchFocus?

    /// The accent-coloured, draggable pin of the note being made.
    func pinView(on mapView: MKMapView, for pin: NewNotePinAnnotation) -> MKAnnotationView {
        let pinView = mapView.dequeueReusableAnnotationView(withIdentifier: Self.reuseIdentifier) as? MKMarkerAnnotationView
            ?? MKMarkerAnnotationView(annotation: pin, reuseIdentifier: Self.reuseIdentifier)
        pinView.annotation = pin
        pinView.isDraggable = true
        pinView.markerTintColor = PlatformMapColor(accent)
        pinView.glyphImage = Self.newNoteGlyph
        pinView.displayPriority = .required
        #if canImport(UIKit)
        pinView.accessibilityLabel = "New Note Pin"
        #else
        pinView.setAccessibilityLabel("New Note Pin")
        #endif
        return pinView
    }

    #if canImport(UIKit)
    private static let newNoteGlyph = UIImage(systemName: "plus")
    #else
    private static let newNoteGlyph = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    #endif

    /// Answers a drag of the new-note pin, whose end drops it there.
    /// - Returns: Whether the view was the new-note pin's; another annotation's drag is its map's own.
    @discardableResult
    func dragStateChanged(of view: MKAnnotationView, to newState: MKAnnotationView.DragState) -> Bool {
        guard let pin = view.annotation as? NewNotePinAnnotation else { return false }
        guard newState == .ending || newState == .canceling else { return true }
        view.dragState = .none
        if let place = BaseCoordinate(pin.coordinate) { newNotePin?.drop(place) }
        return true
    }

    /// Shows the pin the map's owner holds (`newNotePin`), moved to its place, or takes it away; drops one at the middle
    /// of the map on a new center request.
    func show(_ newNotePin: NotesMapNewNotePin?, accent: Color, on mapView: MKMapView) {
        self.newNotePin = newNotePin
        self.accent = accent
        let shownPins = mapView.annotations.compactMap { annotation in annotation as? NewNotePinAnnotation }
        guard let newNotePin else {
            mapView.removeAnnotations(shownPins)
            shownFocus = nil
            return
        }
        if placedCenterRequest == nil { placedCenterRequest = newNotePin.centerRequest }
        if placedCenterRequest != newNotePin.centerRequest, mapView.bounds.width > 0 {
            placedCenterRequest = newNotePin.centerRequest
            if let center = BaseCoordinate(mapView.centerCoordinate) { newNotePin.drop(center) }
        }
        guard let place = newNotePin.place else {
            mapView.removeAnnotations(shownPins)
            return
        }
        let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        if let shownPin = shownPins.first {
            if BaseCoordinate(shownPin.coordinate) != place { shownPin.coordinate = coordinate }
        } else {
            mapView.addAnnotation(NewNotePinAnnotation(coordinate: coordinate))
        }
        showFocus(of: newNotePin, on: mapView)
    }

    /// Centres the map once on a place found by name, a few streets around it.
    private func showFocus(of newNotePin: NotesMapNewNotePin, on mapView: MKMapView) {
        guard newNotePin.focus != shownFocus else { return }
        shownFocus = newNotePin.focus
        guard let focus = newNotePin.focus else { return }
        let center = CLLocationCoordinate2D(latitude: focus.place.latitude, longitude: focus.place.longitude)
        mapView.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: PlaceSearchFocus.shownSpanMeters,
                                             longitudinalMeters: PlaceSearchFocus.shownSpanMeters), animated: true)
    }

    /// Whether `point` of the map is on a marker or a group, whose own menu and gestures it keeps.
    func isOnMarker(_ point: CGPoint, of mapView: MKMapView) -> Bool {
        mapView.annotations.contains { annotation in
            guard !(annotation is NewNotePinAnnotation), let markerView = mapView.view(for: annotation), !markerView.isHidden,
                  let container = markerView.superview else { return false }
            return container.convert(markerView.frame, to: mapView).contains(point)
        }
    }

    /// Drops the new-note pin at a point of the map.
    func drop(at point: CGPoint, on mapView: MKMapView) {
        guard let place = BaseCoordinate(mapView.convert(point, toCoordinateFrom: mapView)) else { return }
        newNotePin?.drop(place)
    }

    #if canImport(UIKit)
    /// A long press on the map, away from a marker, drops the pin where the finger is.
    @objc func mapWasLongPressed(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, newNotePin != nil, let mapView = recognizer.view as? MKMapView else { return }
        let point = recognizer.location(in: mapView)
        guard !isOnMarker(point, of: mapView) else { return }
        drop(at: point, on: mapView)
    }
    #else
    /// A right-click on the map, away from a marker, offers New Note Here.
    @objc func mapWasRightClicked(_ recognizer: NSClickGestureRecognizer) {
        guard let mapView = recognizer.view as? MKMapView else { return }
        let point = recognizer.location(in: mapView)
        guard !isOnMarker(point, of: mapView), let menu = newNoteMenu(at: point, on: mapView) else { return }
        menu.popUp(positioning: nil, at: point, in: mapView)
    }

    /// The right-click menu of a point of the map: New Note Here; nil where the map makes no notes.
    func newNoteMenu(at point: CGPoint, on mapView: MKMapView) -> NSMenu? {
        guard newNotePin != nil else { return nil }
        let menu = NSMenu()
        let item = NSMenuItem(title: "New Note Here", action: #selector(newNoteHereFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = NewNoteMenuPoint(mapView: mapView, point: point)
        menu.addItem(item)
        return menu
    }

    @objc private func newNoteHereFromMenu(_ sender: NSMenuItem) {
        guard let menuPoint = sender.representedObject as? NewNoteMenuPoint, let mapView = menuPoint.mapView else { return }
        drop(at: menuPoint.point, on: mapView)
    }
    #endif

    /// Lets the map drop new-note pins: a long press on iOS, a right-click on the Mac.
    func addGesture(to mapView: MKMapView) {
        #if canImport(UIKit)
        mapView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(mapWasLongPressed(_:))))
        #else
        let rightClick = NSClickGestureRecognizer(target: self, action: #selector(mapWasRightClicked(_:)))
        rightClick.buttonMask = 0x2
        rightClick.delaysSecondaryMouseButtonEvents = false
        mapView.addGestureRecognizer(rightClick)
        #endif
    }
}

#if os(macOS)
/// Where a right-click menu was asked for, which its New Note Here drops the pin at.
private final class NewNoteMenuPoint: NSObject {
    weak var mapView: MKMapView?
    let point: CGPoint

    init(mapView: MKMapView, point: CGPoint) {
        self.mapView = mapView
        self.point = point
    }
}
#endif
