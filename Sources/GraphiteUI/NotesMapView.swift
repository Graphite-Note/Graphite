/**
 * File: NotesMapView.swift
 * ------------------------
 * Layer: UI
 * Description: Notes on MapKit's map view, each marker drawing its note's icon and offering Open Note and Icon… in its
 *              context menu, grouped into numbered markers as the map zooms out, with MapKit's own location control
 *              while the device's location is available. Notes at one place open a card that pages through them.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.5
 * Date: 11/12/2026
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
        /// The highlight and accent the markers were last styled for.
        var styledAppearance: (highlightedPath: VaultPath?, accent: Color)?
        /// The notes at each note's place, by file, for the places of more than one note, in the order of their titles.
        var notesAtPlace: [VaultPath: [VaultPath]] = [:]
        /// One glyph image per symbol, shared by every marker that draws it.
        private var glyphImages: [String: PlatformMapImage] = [:]
        private static let maximumGlyphImages = 512

        init(parent: NotesMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let group = annotation as? MKClusterAnnotation {
                let groupView = mapView.dequeueReusableAnnotationView(withIdentifier: NotesMapView.groupReuseIdentifier) as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: group, reuseIdentifier: NotesMapView.groupReuseIdentifier)
                groupView.annotation = group
                groupView.markerTintColor = platformColor(parent.accent)
                groupView.glyphText = group.memberAnnotations.count.formatted()
                let holdsTheHighlightedNote = group.memberAnnotations.contains { member in
                    (member as? PlacedNoteAnnotation)?.path == parent.highlightedPath
                }
                groupView.displayPriority = holdsTheHighlightedNote ? .required : .defaultHigh
                return groupView
            }
            guard let note = annotation as? PlacedNoteAnnotation else { return nil }
            let noteView = mapView.dequeueReusableAnnotationView(withIdentifier: NotesMapView.noteReuseIdentifier) as? PlacedNoteMarkerView
                ?? PlacedNoteMarkerView(annotation: note, reuseIdentifier: NotesMapView.noteReuseIdentifier)
            noteView.annotation = note
            noteView.clusteringIdentifier = NotesMapView.clusteringIdentifier
            noteView.titleVisibility = .adaptive
            noteView.menuActions = parent.chooseIcon.map { chooseIcon in
                PlacedNoteMenuActions(open: { [weak self] path in self?.parent.open(path) }, chooseIcon: chooseIcon)
            }
            style(noteView, for: note)
            return noteView
        }

        func mapView(_ mapView: MKMapView, didSelect annotationView: MKAnnotationView) {
            guard let annotation = annotationView.annotation else { return }
            mapView.deselectAnnotation(annotation, animated: false)
            if let group = annotation as? MKClusterAnnotation {
                if let showPlace = parent.showPlace, let placeNotes = notesAtOnePlace(in: group) {
                    showPlace(placeNotes)
                } else {
                    mapView.showAnnotations(group.memberAnnotations, animated: true)
                }
            } else if let note = annotation as? PlacedNoteAnnotation {
                if let showPlace = parent.showPlace, let placeNotes = notesAtPlace[note.path] {
                    showPlace(placeNotes)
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
            return notesAtPlace[first.path] ?? members.map(\.path)
        }

        /// Files the notes by place, for the places of more than one note.
        func groupNotesByPlace(_ notes: [PlacedNote], title: (VaultPath) -> String) {
            notesAtPlace = [:]
            for placeNotes in MapPlaceGrouping.groups(of: notes, coordinate: \.coordinate) where placeNotes.count > 1 {
                let paths = placeNotes.map(\.path).sorted { leftPath, rightPath in
                    title(leftPath).localizedStandardCompare(title(rightPath)) == .orderedAscending
                }
                for path in paths { notesAtPlace[path] = paths }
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
            let isAtTheHighlightedPlace = parent.highlightedPath.flatMap { path in notesAtPlace[path] }?.contains(note.path) ?? false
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
        return mapView
    }

    private func update(_ mapView: BaseLaidOutMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        MapUserTracking.offerControl(on: mapView, isOffered: deviceLocation != nil)
        if coordinator.shownNotes != notes, PlacedNote.samePlaces(coordinator.shownNotes, notes) {
            coordinator.updateIcons(on: mapView, to: notes)
            coordinator.shownNotes = notes
        } else if coordinator.shownNotes != notes {
            mapView.removeAnnotations(MapUserTracking.annotationsBesidesThePerson(on: mapView))
            // Filed by place first: each marker's grouping depends on whether it shares the open note's place.
            coordinator.groupNotesByPlace(notes, title: title)
            mapView.addAnnotations(notes.map { note in PlacedNoteAnnotation(note: note, title: title(note.path)) })
            // Other notes, such as another note's neighbors or a new filter, are framed again.
            coordinator.placedFitRequest = nil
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
    }

    /// Frames every note once the map has a size, again on each request (Show All, which also
    /// stops following the person), and leaves the camera where the person put it otherwise.
    fileprivate func placeCamera(on mapView: MKMapView, coordinator: Coordinator) {
        guard mapView.bounds.width > 0, mapView.bounds.height > 0, coordinator.placedFitRequest != fitRequest else { return }
        let noteAnnotations = mapView.annotations.filter { annotation in annotation is PlacedNoteAnnotation }
        guard !noteAnnotations.isEmpty else { return }
        MapUserTracking.stopFollowingThePerson(on: mapView)
        if noteAnnotations.count == 1, let onlyNote = noteAnnotations.first {
            mapView.setRegion(MKCoordinateRegion(center: onlyNote.coordinate, latitudinalMeters: Self.singleNoteSpan, longitudinalMeters: Self.singleNoteSpan), animated: false)
        } else {
            let notesRectangle = noteAnnotations.reduce(MKMapRect.null) { rectangle, annotation in
                rectangle.union(MKMapRect(origin: MKMapPoint(annotation.coordinate), size: MKMapSize(width: 0, height: 0)))
            }
            mapView.setVisibleMapRect(notesRectangle, edgePadding: Self.framingInsets, animated: false)
        }
        coordinator.placedFitRequest = fitRequest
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
            leftNote.path == rightNote.path && leftNote.coordinate == rightNote.coordinate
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
}

/// One note on the map. Its icon changes in place when the note's does, so the map is neither filled again nor framed
/// again for it.
final class PlacedNoteAnnotation: NSObject, MKAnnotation {
    let path: VaultPath
    let coordinate: CLLocationCoordinate2D
    let title: String?
    var icon: NoteIcon?

    init(note: PlacedNote, title: String) {
        path = note.path
        coordinate = CLLocationCoordinate2D(latitude: note.coordinate.latitude, longitude: note.coordinate.longitude)
        self.title = title
        icon = note.icon
    }
}

/// MapKit's marker for a note, which also offers its note's actions in a context menu, as a file's row does.
final class PlacedNoteMarkerView: MKMarkerAnnotationView {
    /// Nil offers no menu.
    var menuActions: PlacedNoteMenuActions? {
        didSet { describeActionsForAccessibility() }
    }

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

    #if canImport(UIKit)
    /// VoiceOver offers the menu's actions on the marker itself.
    private func describeActionsForAccessibility() {
        accessibilityCustomActions = menuActions == nil ? nil : [
            UIAccessibilityCustomAction(name: "Icon…") { [weak self] _ in
                self?.chooseIcon()
                return true
            },
        ]
    }
    #else
    private func describeActionsForAccessibility() {}

    override func menu(for event: NSEvent) -> NSMenu? {
        guard menuActions != nil, note != nil else { return super.menu(for: event) }
        let menu = NSMenu()
        for (title, action) in [("Open Note", #selector(openNoteFromMenu(_:))), ("Icon…", #selector(chooseIconFromMenu(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    // Not named perform(_:), which is NSObject's performSelector: and never reaches a menu's action.
    @objc private func openNoteFromMenu(_ sender: NSMenuItem) { openNote() }
    @objc private func chooseIconFromMenu(_ sender: NSMenuItem) { chooseIcon() }
    #endif
}

#if canImport(UIKit)
extension PlacedNoteMarkerView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard menuActions != nil, note != nil else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Open Note", image: UIImage(systemName: "arrow.up.forward.square")) { _ in self?.openNote() },
                UIAction(title: "Icon…", image: UIImage(systemName: "face.smiling")) { _ in self?.chooseIcon() },
            ])
        }
    }
}
#endif
