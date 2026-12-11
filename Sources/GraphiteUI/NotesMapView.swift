/**
 * File: NotesMapView.swift
 * ------------------------
 * Layer: UI
 * Description: Notes on MapKit's map view, each marker drawing its note's icon, grouped into numbered markers as the
 *              map zooms out, with MapKit's own location control while the device's location is available.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.3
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
/// context menu changes it.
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

    private static let noteReuseIdentifier = "PlacedNote"
    private static let groupReuseIdentifier = "PlacedNoteGroup"
    private static let clusteringIdentifier = "PlacedNotes"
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
                mapView.showAnnotations(group.memberAnnotations, animated: true)
            } else if let note = annotation as? PlacedNoteAnnotation {
                parent.open(note.path)
            }
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            MapUserTracking.trackingModeChanged(on: mapView, to: mode, control: parent.locationControl, location: parent.deviceLocation)
        }

        /// The open note stands out, and is never hidden in a group.
        func style(_ noteView: MKMarkerAnnotationView, for note: PlacedNoteAnnotation) {
            let isHighlighted = note.path == parent.highlightedPath
            noteView.markerTintColor = isHighlighted ? platformColor(parent.accent) : PlatformMapColor.systemGray
            noteView.displayPriority = isHighlighted ? .required : .defaultHigh
            noteView.clusteringIdentifier = isHighlighted ? nil : NotesMapView.clusteringIdentifier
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
