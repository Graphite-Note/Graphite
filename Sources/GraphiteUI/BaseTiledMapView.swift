/**
 * File: BaseTiledMapView.swift
 * ----------------------------
 * Layer: UI
 * Description: A Bases map drawn over raster tiles in MapKit's map view, with New Note Here's pin (a long press or a
 *              right-click), and what the MapKit maps share: the map view that reports its layout, and MapKit's own
 *              location control.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 27/12/2026
 */

import SwiftUI
import MapKit
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Raster tiles from one template of a map view's `mapTiles`. A tile is fetched only from
/// the address the template names, with a session that keeps no cookies, credentials or
/// disk cache, and a response larger than `maximumTileBytes` is refused.
final class BaseMapTileOverlay: MKTileOverlay {
    /// A 256-point tile at twice the scale is well under a megabyte; anything far larger
    /// is not a map tile.
    static let maximumTileBytes = 4 * 1_048_576
    /// The Maps plugin gives MapLibre 256-point tiles.
    private static let tileSide: CGFloat = 256

    let tileTemplate: BaseMapTileTemplate
    private let session: URLSession

    init(tileTemplate: BaseMapTileTemplate, session: URLSession = BaseMapTileOverlay.tileSession) {
        self.tileTemplate = tileTemplate
        self.session = session
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: Self.tileSide, height: Self.tileSide)
    }

    /// Shared by every tiled map, so tiles seen once stay in memory while the app runs.
    static let tileSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = URLCache(memoryCapacity: 32 * 1_048_576, diskCapacity: 0)
        return URLSession(configuration: configuration)
    }()

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let deliver = TileResultHandler(result)
        guard let tileURL = tileTemplate.url(column: path.x, row: path.y, zoom: path.z, scale: Double(path.contentScaleFactor)) else {
            deliver(nil, GraphiteError.invalidFile("This map tile has no web address."))
            return
        }
        let session = session
        Task.detached(priority: .utility) {
            do { deliver(try await Self.tileData(at: tileURL, session: session), nil) } catch { deliver(nil, error) }
        }
    }

    static func tileData(at tileURL: URL, session: URLSession) async throws -> Data {
        let tooLargeError = GraphiteError.oversized("This map tile is larger than \(maximumTileBytes / 1_048_576) MB.")
        let (bytes, response) = try await session.bytes(from: tileURL)
        if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
            throw GraphiteError.unavailable("The map tile could not be downloaded (HTTP \(httpResponse.statusCode)).")
        }
        guard response.expectedContentLength <= Int64(maximumTileBytes) else { throw tooLargeError }
        var tileData = Data()
        for try await byte in bytes {
            tileData.append(byte)
            guard tileData.count <= maximumTileBytes else { throw tooLargeError }
        }
        return tileData
    }
}

/// MapKit's handler for one tile. MapKit accepts it from any thread, and each handler is
/// called exactly once, so it can cross to the task that downloads the tile.
private struct TileResultHandler: @unchecked Sendable {
    private let handler: (Data?, (any Error)?) -> Void
    init(_ handler: @escaping (Data?, (any Error)?) -> Void) { self.handler = handler }
    func callAsFunction(_ tileData: Data?, _ error: (any Error)?) { handler(tileData, error) }
}

/// One marker of a map with custom tiles: one note, or the notes at one place, which its card pages through.
final class BaseMapMarkerAnnotation: NSObject, MKAnnotation {
    /// The notes at the marker's place, in the base's order; the first one's pin is drawn.
    let memberPaths: [VaultPath]
    /// Moved when the note's coordinates are changed, which MapKit observes.
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let title: String?
    var path: VaultPath { memberPaths[0] }
    /// The first note's place that is drawn here; a note with several has a marker for each.
    let identifier: PlacedNote.Identifier

    init(memberPaths: [VaultPath], placeIndex: Int = 0, coordinate: CLLocationCoordinate2D, title: String) {
        precondition(!memberPaths.isEmpty, "A marker stands for at least one note.")
        self.memberPaths = memberPaths
        identifier = PlacedNote.Identifier(path: memberPaths[0], placeIndex: placeIndex)
        self.coordinate = coordinate
        self.title = title
    }

    convenience init(path: VaultPath, coordinate: CLLocationCoordinate2D, title: String) {
        self.init(memberPaths: [path], coordinate: coordinate, title: title)
    }

    /// Whether the selected note is one of the marker's: the card's page may be any of them.
    func stands(for selectedPath: VaultPath?) -> Bool {
        guard let selectedPath else { return false }
        return memberPaths.contains(selectedPath)
    }
}

/// MapKit's map view, telling its coordinator when it is laid out: SwiftUI can update the
/// map before it has a size, and the camera is placed once it has one.
final class BaseLaidOutMapView: MKMapView {
    var didLayOut: (() -> Void)?

    #if canImport(UIKit)
    override func layoutSubviews() {
        super.layoutSubviews()
        didLayOut?()
    }
    #else
    override func layout() {
        super.layout()
        didLayOut?()
    }
    #endif
}

/// MapKit's own location control on a MapKit map view (`NotesMapView`, `BaseTiledMapView`): the
/// map view's tracking button on the iPad, the iPhone and the Mac. MapKit asks for no access
/// itself, so the first use of the button asks through `MapUserLocationControl`; until then the map
/// neither shows nor follows the person, and nothing about location runs.
@MainActor
enum MapUserTracking {
    static func offerControl(on mapView: MKMapView, isOffered: Bool) {
        if mapView.showsUserTrackingButton != isOffered { mapView.showsUserTrackingButton = isOffered }
    }

    /// The person changed how the map follows them with the button: the first time, access is
    /// asked; once granted the map shows and follows them; refused, it stops trying and the
    /// control explains how to turn access on.
    static func trackingModeChanged(on mapView: MKMapView, to mode: MKUserTrackingMode, control: MapUserLocationControl,
                                    location: (any DeviceLocation)?) {
        guard mode != .none, let location else { return }
        Task { [weak mapView] in
            let use = await control.controlWasUsed(with: location)
            guard let mapView else { return }
            switch use {
            case .alreadyAllowed:
                break
            case .justAllowed:
                mapView.showsUserLocation = true
                mapView.setUserTrackingMode(.follow, animated: true)
            case .refused:
                mapView.setUserTrackingMode(.none, animated: false)
            }
        }
    }

    /// Lets a camera placed by Graphite (Show All, a base's view) stay rather than follow the person.
    static func stopFollowingThePerson(on mapView: MKMapView) {
        if mapView.userTrackingMode != .none { mapView.setUserTrackingMode(.none, animated: false) }
    }

    /// The map's annotations other than the person's own position, which MapKit keeps.
    static func annotationsBesidesThePerson(on mapView: MKMapView) -> [any MKAnnotation] {
        mapView.annotations.filter { annotation in !(annotation is MKUserLocation) }
    }
}

/// Where a tiled map's camera goes: a region, around every marker, or, with nothing to show,
/// where MapKit opens a map (around the device's country), never latitude 0, longitude 0.
enum BaseMapCameraTarget: Equatable {
    case region(MKCoordinateRegion)
    case fittingMarkers
    case mapKitOpening

    static func == (leftTarget: BaseMapCameraTarget, rightTarget: BaseMapCameraTarget) -> Bool {
        switch (leftTarget, rightTarget) {
        case (.fittingMarkers, .fittingMarkers), (.mapKitOpening, .mapKitOpening): true
        case (.region(let leftRegion), .region(let rightRegion)):
            leftRegion.center.latitude == rightRegion.center.latitude && leftRegion.center.longitude == rightRegion.center.longitude
                && leftRegion.span.latitudeDelta == rightRegion.span.latitudeDelta && leftRegion.span.longitudeDelta == rightRegion.span.longitudeDelta
        default: false
        }
    }
}

/// Where a Bases map view's camera goes (`BaseMapView`, `BaseTiledMapView`).
@MainActor
extension BaseMapCameraTarget {
    /// The zoom a map without markers opens at on the person's position: a town and its surroundings.
    static let personPositionZoom = 12.0

    /// The configured center at the configured zoom, the markers' middle at the configured
    /// zoom, or, like the plugin without a center and zoom, every marker in sight. Without
    /// markers: the person's position, else the vault's placed notes, else MapKit's own opening
    /// region; never latitude 0, longitude 0, in the Atlantic.
    static func forView(center: BaseCoordinate?, defaultZoom: Double?, markerCoordinates: [CLLocationCoordinate2D], opening: BaseMapOpening?,
                        size: CGSize) -> BaseMapCameraTarget {
        if let center {
            return .region(BaseMapView.region(center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                                              zoom: defaultZoom ?? BaseMapOptions.defaultZoom, size: size))
        } else if !markerCoordinates.isEmpty {
            guard let defaultZoom else { return .fittingMarkers }
            return .region(BaseMapView.region(center: BaseMapView.centerCoordinate(of: markerCoordinates), zoom: defaultZoom, size: size))
        }
        switch opening {
        case .person(let position)?:
            return .region(BaseMapView.region(center: CLLocationCoordinate2D(latitude: position.latitude, longitude: position.longitude),
                                              zoom: defaultZoom ?? personPositionZoom, size: size))
        case .vaultPlaces(let places)?:
            return .region(region(fitting: places.map { place in CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude) }))
        case .nothingKnown?, nil:
            return .mapKitOpening
        }
    }

    /// Room around the vault's places, so the markers nearest the edges stay in sight.
    private static let fittingMargin = 1.3
    /// The smallest span shown around places that are all close together, in degrees: a town.
    private static let minimumFittingDelta: CLLocationDegrees = 0.05

    /// A region showing every coordinate, with a margin.
    static func region(fitting coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let fitted = MKCoordinateRegion(MKMapRect(framing: coordinates))
        return MKCoordinateRegion(center: fitted.center, span: MKCoordinateSpan(
            latitudeDelta: min(max(fitted.span.latitudeDelta * fittingMargin, minimumFittingDelta), BaseMapView.maximumLatitudeDelta),
            longitudeDelta: min(max(fitted.span.longitudeDelta * fittingMargin, minimumFittingDelta), BaseMapView.maximumLongitudeDelta)))
    }
}

/// What a Bases map with no markers and no configured center opens on.
enum BaseMapOpening: Hashable {
    /// The person's last known position, when they let Graphite use it before.
    case person(BaseCoordinate)
    /// The vault's placed notes, never empty.
    case vaultPlaces([BaseCoordinate])
    /// Neither: MapKit's own opening region.
    case nothingKnown
}

/// A map whose background is raster tiles from the base's `mapTiles`. SwiftUI's `Map`
/// draws only Apple's maps, so this one wraps MapKit's map view, which takes tile
/// overlays. The first template replaces Apple's map, so none of it is loaded; later ones
/// are drawn over it, as the plugin layers them. Markers look and select as in
/// `BaseMapView`, which shows the selected marker's callout.
@MainActor
struct BaseTiledMapView {
    let tileTemplates: [BaseMapTileTemplate]
    let annotations: [BaseMapMarkerAnnotation]
    let cameraTarget: BaseMapCameraTarget
    /// Changes with the view, its center or its zoom, which always place the camera again.
    let cameraConfiguration: AnyHashable
    /// Changes when markers move or the map is resized, which place the camera again only
    /// until the person moves the map, as in `BaseMapView`.
    let cameraLayout: Int
    /// The closest and farthest the camera may be, in meters, from `minZoom` and `maxZoom`.
    let cameraDistances: ClosedRange<CLLocationDistance>
    @Binding var selectedPath: VaultPath?
    /// The pin drawn for a marker, selected or not.
    let pinImage: (PlacedNote.Identifier, Bool) -> CGImage?
    /// Changes when any marker's icon or colour does: the pins shown are drawn again.
    var markerLookSignature = 0
    /// What the location control decided, for the notice the base's map shows.
    let locationControl: MapUserLocationControl
    /// Nil shows no location control.
    let deviceLocation: (any DeviceLocation)?
    /// Fetches the tiles.
    var tileSession = BaseMapTileOverlay.tileSession
    /// The pin a new note starts from, dropped by a long press or a right-click's New Note Here; nil makes no notes.
    var newNotePin: NotesMapNewNotePin? = nil
    var accent: Color = .accentColor
    /// Takes the long presses a note's block hands over for New Note Here (`NewNoteHereOwnsMapPress`).
    var newNoteDropper: NewNoteHereDropper? = nil

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: BaseTiledMapView
        var shownTemplates: [BaseMapTileTemplate] = []
        /// The markers on the map, compared by their notes, so a note joining or leaving a place draws its markers again.
        var shownMarkers: [BaseMapMarkerAnnotation] = []
        var shownMarkerLook: Int?
        var placedCameraConfiguration: AnyHashable?
        var placedCameraLayout: Int?
        var isPositionedByUser = false
        /// Set while the camera is placed from here, so only the person's moves count as theirs.
        var isPlacingCamera = false
        let newNotePinController = MapNewNotePinController()

        init(parent: BaseTiledMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let tileOverlay = overlay as? MKTileOverlay else { return MKOverlayRenderer(overlay: overlay) }
            return MKTileOverlayRenderer(tileOverlay: tileOverlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let newNotePin = annotation as? NewNotePinAnnotation { return newNotePinController.pinView(on: mapView, for: newNotePin) }
            guard let marker = annotation as? BaseMapMarkerAnnotation else { return nil }
            let reuseIdentifier = "BaseMapMarker"
            let annotationView = mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier) ?? BaseTiledMapPinView(annotation: marker, reuseIdentifier: reuseIdentifier)
            annotationView.annotation = marker
            annotationView.canShowCallout = false
            setPin(of: annotationView, for: marker, isSelected: marker.stands(for: parent.selectedPath))
            return annotationView
        }

        func mapView(_ mapView: MKMapView, didSelect annotationView: MKAnnotationView) {
            guard let marker = annotationView.annotation as? BaseMapMarkerAnnotation else { return }
            setPin(of: annotationView, for: marker, isSelected: true)
            if !marker.stands(for: parent.selectedPath) { parent.selectedPath = marker.path }
        }

        func mapView(_ mapView: MKMapView, didDeselect annotationView: MKAnnotationView) {
            guard let marker = annotationView.annotation as? BaseMapMarkerAnnotation else { return }
            setPin(of: annotationView, for: marker, isSelected: false)
            // MapKit also deselects a marker that is taken off the map, as when the notes changed: its card stays open.
            guard shownMarkers.contains(where: { shownMarker in shownMarker === marker }) else { return }
            if marker.stands(for: parent.selectedPath) { parent.selectedPath = nil }
        }

        func mapView(_ mapView: MKMapView, annotationView view: MKAnnotationView, didChange newState: MKAnnotationView.DragState,
                     fromOldState oldState: MKAnnotationView.DragState) {
            newNotePinController.dragStateChanged(of: view, to: newState)
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            if !isPlacingCamera { isPositionedByUser = true }
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            MapUserTracking.trackingModeChanged(on: mapView, to: mode, control: parent.locationControl, location: parent.deviceLocation)
        }

        func setPin(of annotationView: MKAnnotationView, for marker: BaseMapMarkerAnnotation, isSelected: Bool) {
            guard let pinImage = parent.pinImage(marker.identifier, isSelected) else { return }
            #if canImport(UIKit)
            annotationView.image = UIImage(cgImage: pinImage, scale: annotationView.traitCollection.displayScale, orientation: .up)
            annotationView.accessibilityLabel = marker.title
            #else
            let scale = annotationView.window?.backingScaleFactor ?? 2
            annotationView.image = NSImage(cgImage: pinImage, size: CGSize(width: CGFloat(pinImage.width) / scale, height: CGFloat(pinImage.height) / scale))
            annotationView.setAccessibilityLabel(marker.title)
            #endif
        }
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
        coordinator.newNotePinController.addGesture(to: mapView)
        newNoteDropper?.drop = { [weak mapView, weak coordinator] point in
            guard let mapView, let controller = coordinator?.newNotePinController, !controller.isOnMarker(point, of: mapView) else { return }
            controller.drop(at: point, on: mapView)
        }
        return mapView
    }

    private func update(_ mapView: BaseLaidOutMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        MapUserTracking.offerControl(on: mapView, isOffered: deviceLocation != nil)
        if coordinator.shownTemplates != tileTemplates {
            mapView.removeOverlays(mapView.overlays)
            for (position, tileTemplate) in tileTemplates.enumerated() {
                let overlay = BaseMapTileOverlay(tileTemplate: tileTemplate, session: tileSession)
                overlay.canReplaceMapContent = position == 0
                mapView.addOverlay(overlay, level: .aboveLabels)
            }
            coordinator.shownTemplates = tileTemplates
        }
        if coordinator.shownMarkers.map(\.memberPaths) != annotations.map(\.memberPaths)
            || coordinator.shownMarkers.map(\.identifier) != annotations.map(\.identifier) {
            coordinator.shownMarkers = []
            mapView.removeAnnotations(MapUserTracking.annotationsBesidesThePerson(on: mapView))
            mapView.addAnnotations(annotations)
            coordinator.shownMarkers = annotations
        } else {
            moveMarkers(of: coordinator)
            if coordinator.shownMarkerLook != markerLookSignature {
                // An icon or a colour changed, such as one chosen on this map: the markers stay, their pins are drawn again.
                for case let marker as BaseMapMarkerAnnotation in mapView.annotations {
                    guard let annotationView = mapView.view(for: marker) else { continue }
                    coordinator.setPin(of: annotationView, for: marker, isSelected: marker.stands(for: selectedPath))
                }
            }
        }
        coordinator.shownMarkerLook = markerLookSignature
        mapView.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: cameraDistances.lowerBound,
                                                            maxCenterCoordinateDistance: cameraDistances.upperBound)
        // The markers on the map were made by an earlier update, so they are found by file.
        func standsForTheSelection(_ annotation: any MKAnnotation) -> Bool {
            (annotation as? BaseMapMarkerAnnotation)?.stands(for: selectedPath) == true
        }
        let isSelectionShown = mapView.selectedAnnotations.contains(where: standsForTheSelection)
        if !isSelectionShown {
            for annotation in mapView.selectedAnnotations { mapView.deselectAnnotation(annotation, animated: true) }
            if let selectedMarker = mapView.annotations.first(where: standsForTheSelection) {
                mapView.selectAnnotation(selectedMarker, animated: true)
            }
        }
        placeCamera(on: mapView, coordinator: coordinator)
        coordinator.newNotePinController.show(newNotePin, accent: accent, on: mapView)
    }

    /// Moves the markers of notes whose coordinates changed, on a map that shows the same notes as before; the
    /// selected one stays selected. The markers come in the same order, so a note's second place is not taken for its first.
    private func moveMarkers(of coordinator: Coordinator) {
        for (marker, movedMarker) in zip(coordinator.shownMarkers, annotations)
        where movedMarker.coordinate.latitude != marker.coordinate.latitude || movedMarker.coordinate.longitude != marker.coordinate.longitude {
            marker.coordinate = movedMarker.coordinate
        }
    }

    /// Places the camera when the configuration changed, or when the layout changed and
    /// the person has not moved the map. A map without a size yet waits for its layout.
    fileprivate func placeCamera(on mapView: MKMapView, coordinator: Coordinator) {
        guard mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
        let isNewConfiguration = coordinator.placedCameraConfiguration != cameraConfiguration
        guard isNewConfiguration || (coordinator.placedCameraLayout != cameraLayout && !coordinator.isPositionedByUser) else { return }
        coordinator.isPlacingCamera = true
        defer { coordinator.isPlacingCamera = false }
        MapUserTracking.stopFollowingThePerson(on: mapView)
        switch cameraTarget {
        case .region(let region): mapView.setRegion(region, animated: false)
        case .fittingMarkers:
            // The markers on the map, without the person's position.
            mapView.showAnnotations(mapView.annotations.filter { annotation in annotation is BaseMapMarkerAnnotation }, animated: false)
        case .mapKitOpening: break
        }
        coordinator.placedCameraConfiguration = cameraConfiguration
        coordinator.placedCameraLayout = cameraLayout
        if isNewConfiguration { coordinator.isPositionedByUser = false }
    }
}

#if canImport(UIKit)
extension BaseTiledMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateUIView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#else
extension BaseTiledMapView: NSViewRepresentable {
    func makeNSView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateNSView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#endif

// MARK: VoiceOver's press on the Mac

// MapKit answers it on the iPad and the iPhone; on the Mac its markers have no action (HUNT-1917).

/// The numbered marker of a group of notes.
final class MapGroupMarkerView: MKMarkerAnnotationView {
    #if os(macOS)
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool { chooseOnItsMap() }
    #endif
}

/// The pin of a note on a base's map with tiles of its own.
final class BaseTiledMapPinView: MKAnnotationView {
    #if os(macOS)
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool { chooseOnItsMap() }
    #endif
}

#if os(macOS)
extension MKAnnotationView {
    /// Chooses the marker on the map it is on, as a click does.
    /// - Returns: False while it is on no map.
    func chooseOnItsMap() -> Bool {
        guard let annotation else { return false }
        var ancestor = superview
        while let view = ancestor {
            if let mapView = view as? MKMapView {
                mapView.selectAnnotation(annotation, animated: false)
                return true
            }
            ancestor = view.superview
        }
        return false
    }
}
#endif
