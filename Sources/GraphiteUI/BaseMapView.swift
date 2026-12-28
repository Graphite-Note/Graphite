/**
 * File: BaseMapView.swift
 * -----------------------
 * Layer: UI
 * Description: The Maps plugin's map view of a base, drawn with MapKit: a marker per place of files with coordinates,
 *              whose card opens the note or changes its icon and pages through the notes at one place, and New Note
 *              Here (a touch and hold or a right-click drops a pin whose card makes the note New makes, at that place,
 *              and finds a place by name to move the pin to); and Pick on Map's map of one pin (`PlacePickerMapView`)
 *              and the place suggestions of both (`PlaceSuggestions`), kept here with the other MapKit code.
 *
 * Authors: Bahey Shalash
 * Version: 0.15
 * Date: 27/12/2026
 */

import SwiftUI
import MapKit
import GraphiteCore
import GraphiteApple

/// The Maps plugin's `map` view, drawn with MapKit: one marker per file with
/// coordinates, colored and iconned from the configured properties. A background of
/// raster tiles from `mapTiles` is drawn by `BaseTiledMapView`; otherwise the map is
/// Apple's.
struct BaseMapView: View {
    /// Web-map ground resolution at zoom 0 on the equator, in meters per point.
    private static let metersPerPointAtZoomZero = 156_543.033_92

    let result: BaseQueryResult
    @Environment(\.accent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let actions: BaseViewActions
    /// The vault's placed notes, which a map with no markers and no center opens on.
    let vaultPlaces: () async -> [BaseCoordinate]
    /// Writes an icon chosen on the map into its note; nil offers no Icon button (a base on paper).
    let markerIconChange: BaseMapMarkerIconChange?
    /// Makes a note where a long press or a right-click's New Note Here dropped its pin, as New does; nil makes none.
    let newNote: BaseMapNewNote?
    /// The pin waiting for its note, with the card that names it.
    @State private var newNotePlace: BaseCoordinate?
    /// A place found by name in the new-note card, which the map shows.
    @State private var newNoteFocus: PlaceSearchFocus?
    /// How far the new-note pin is being dragged on Apple's map.
    @State private var newNotePinDrag: CGSize = .zero
    /// Drops the pin when the note's block hands a long press on the map over (`NewNoteHereOwnsMapPress`).
    @State private var newNoteDropper = NewNoteHereDropper()
    private static let mapSpace = NamedCoordinateSpace.named("BaseMap")
    @State private var iconPickerRequest: NoteIconPickerRequest?
    @Environment(\.deviceLocation) private var deviceLocation
    @State private var locationControl = MapUserLocationControl()
    /// What a map with no markers and no configured center opens on, once read.
    @State private var opening: BaseMapOpening?
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedPath: VaultPath?
    @State private var positionedCamera: CameraConfiguration?
    /// Worked out once per result, not again whenever a pin is selected.
    let markers: [Marker]
    /// The markers gathered by place (`MapPlaceGrouping`), in the base's order: one pin each, with the count of its
    /// notes when there are several, so no note's pin hides under another's.
    let places: [Place]
    /// Changes when any marker moves, appears or disappears.
    private let markerLayoutSignature: Int
    /// Changes when any marker's icon or colour does, which the tiled map draws again.
    private let markerLookSignature: Int

    private var options: BaseMapOptions { result.view.map }

    struct Marker: Identifiable {
        let row: BaseResultRow
        let coordinate: CLLocationCoordinate2D
        /// The icon the marker's text names, which the picker starts from.
        let icon: NoteIcon?
        let glyph: MapMarkerGlyph?
        let place: BaseCoordinate
        /// Which of the note's places this is: a note with several has a marker for each.
        let placeIndex: Int
        var id: PlacedNote.Identifier { PlacedNote.Identifier(path: row.path, placeIndex: placeIndex) }
    }

    /// The notes at one place, drawn as the first one's pin with their count.
    struct Place: Identifiable {
        let markers: [Marker]
        var first: Marker { markers[0] }
        var id: PlacedNote.Identifier { first.id }

        /// A note with two places a few metres apart is one of the notes here once.
        init(markers: [Marker]) {
            var listedPaths: Set<VaultPath> = []
            self.markers = markers.filter { marker in listedPaths.insert(marker.row.path).inserted }
        }

        func contains(_ path: VaultPath?) -> Bool { markers.contains { marker in marker.row.path == path } }
    }

    /// The camera the base configures for a view.
    private struct CameraConfiguration: Hashable {
        let viewIdentifier: Int
        let center: BaseCoordinate?
        let defaultZoom: Double?
    }

    /// Everything the automatic camera depends on.
    private struct CameraInputs: Hashable {
        let configuration: CameraConfiguration
        let markerLayoutSignature: Int
        let opening: BaseMapOpening?
        let width: Int
        let height: Int
    }

    init(result: BaseQueryResult, actions: BaseViewActions, vaultPlaces: @escaping () async -> [BaseCoordinate],
         markerIconChange: BaseMapMarkerIconChange? = nil, newNote: BaseMapNewNote? = nil) {
        self.result = result
        self.actions = actions
        self.vaultPlaces = vaultPlaces
        self.markerIconChange = markerIconChange
        self.newNote = newNote
        markers = result.groups.flatMap(\.rows).flatMap { row in
            let icon = row.presentation.markerIcon.flatMap(MapMarkerGlyph.icon(forMarkerText:))
            return row.presentation.coordinates.enumerated().map { placeIndex, coordinate in
                Marker(row: row, coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
                       icon: icon, glyph: MapMarkerGlyph(icon: icon), place: coordinate, placeIndex: placeIndex)
            }
        }
        places = MapPlaceGrouping.groups(of: markers, coordinate: \.place).map(Place.init(markers:))
        var layoutHasher = Hasher()
        var lookHasher = Hasher()
        for marker in markers {
            layoutHasher.combine(marker.coordinate.latitude)
            layoutHasher.combine(marker.coordinate.longitude)
            lookHasher.combine(marker.glyph)
            lookHasher.combine(marker.row.presentation.markerColor)
        }
        markerLayoutSignature = layoutHasher.finalize()
        markerLookSignature = lookHasher.finalize()
    }

    /// What `mapTiles` asks for in the current appearance.
    private var background: BaseMapBackground? { options.background(isDark: colorScheme == .dark) }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if case .rasterTiles(let tileTemplates)? = background {
                    tiledMap(tileTemplates, size: geometry.size)
                } else {
                    appleMap(size: geometry.size)
                }
            }
            .modifier(NewNoteHereOwnsMapPress(makesNotes: newNote != nil, dropper: newNoteDropper))
            .overlay(alignment: .bottom) {
                if newNotePlace == nil, let selectedPath, let place = places.first(where: { place in place.contains(selectedPath) }) {
                    callout(for: place).padding(12)
                }
            }
            .modifier(NotesMapNewNoteCard(place: $newNotePlace, focus: $newNoteFocus, padding: 12,
                                          create: { name, place in await newNote?.create(name, place) }))
            .overlay(alignment: .topLeading) { notices.padding(10) }
        }
        .task(id: needsOpening) { await readOpening() }
        // A note deleted, or without its place, closes its card for good: it does not open again when the note comes back.
        .onChange(of: markerLayoutSignature) {
            if !places.contains(where: { place in place.contains(selectedPath) }) { selectedPath = nil }
        }
        .modifier(NoteIconPickerPresentation(request: $iconPickerRequest, setIcon: { icon in
            guard let notePath = iconPickerRequest?.notePath ?? selectedPath else { return }
            markerIconChange?.change(notePath, icon)
        }, report: { _ in }))
    }

    // MARK: New Note Here on Apple's map

    /// A pin can be dropped where the map makes notes, away from the markers, whose card a press keeps.
    private func canDropNewNotePin(at point: CGPoint, with proxy: MapProxy) -> Bool {
        guard newNote != nil else { return false }
        return !places.contains { place in
            guard let markerPoint = proxy.convert(place.first.coordinate, to: Self.mapSpace) else { return false }
            return hypot(markerPoint.x - point.x, markerPoint.y - point.y) < 22
        }
    }

    private func dropNewNotePin(at point: CGPoint, with proxy: MapProxy) {
        guard let coordinate = proxy.convert(point, from: Self.mapSpace), let place = BaseCoordinate(coordinate) else { return }
        selectedPath = nil
        newNotePlace = place
    }

    /// Dragging the pin moves the point it stands on by the drag.
    private func newNotePinDragGesture(with proxy: MapProxy) -> some Gesture {
        DragGesture(coordinateSpace: Self.mapSpace)
            .onChanged { drag in newNotePinDrag = drag.translation }
            .onEnded { drag in
                newNotePinDrag = .zero
                guard let place = newNotePlace,
                      let standingPoint = proxy.convert(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), to: Self.mapSpace),
                      let moved = proxy.convert(CGPoint(x: standingPoint.x + drag.translation.width, y: standingPoint.y + drag.translation.height),
                                                from: Self.mapSpace) else { return }
                newNotePlace = BaseCoordinate(moved) ?? place
            }
    }

    /// A map with nothing of its own to place its camera reads where to open.
    private var needsOpening: Bool { markers.isEmpty && result.mapCenter == nil }

    /// The person's last known position when they let Graphite use it before (this asks nothing
    /// and starts no location updates), else the vault's placed notes.
    private func readOpening() async {
        guard needsOpening else {
            opening = nil
            return
        }
        if let position = deviceLocation?.lastKnownPosition {
            opening = .person(position)
            return
        }
        let places = await vaultPlaces()
        opening = places.isEmpty ? .nothingKnown : .vaultPlaces(places)
    }

    private func appleMap(size: CGSize) -> some View {
        MapReader { proxy in appleMap(size: size, proxy: proxy) }
    }

    private func appleMap(size: CGSize, proxy: MapProxy) -> some View {
        Map(position: $position, bounds: cameraBounds(for: size)) {
            if let newNotePlace {
                Annotation("New Note", coordinate: CLLocationCoordinate2D(latitude: newNotePlace.latitude, longitude: newNotePlace.longitude),
                           anchor: .bottom) {
                    NewNoteMapPin(accent: accent).offset(newNotePinDrag).highPriorityGesture(newNotePinDragGesture(with: proxy))
                }
                .annotationTitles(.hidden)
            }
            ForEach(places) { place in
                Annotation(BaseValue.file(place.first.row.path).displayText, coordinate: place.first.coordinate, anchor: .center) {
                    BaseMapPin(place: place, isSelected: place.contains(selectedPath), accent: accent)
                        .onTapGesture { if !place.contains(selectedPath) { selectedPath = place.first.row.path } }
                        .accessibilityAddTraits(.isButton)
                        // A tap gesture is no accessibility action: VoiceOver's press on the Mac did nothing.
                        .accessibilityAction { if !place.contains(selectedPath) { selectedPath = place.first.row.path } }
                }
                .annotationTitles(.hidden)
            }
            if locationControl.showsPerson { UserAnnotation() }
        }
        .coordinateSpace(Self.mapSpace)
        .gesture(NewNoteHerePress(coordinateSpace: Self.mapSpace, canDrop: { point in canDropNewNotePin(at: point, with: proxy) },
                                  drop: { point in dropNewNotePin(at: point, with: proxy) }))
        .onAppear {
            newNoteDropper.drop = { point in if canDropNewNotePin(at: point, with: proxy) { dropNewNotePin(at: point, with: proxy) } }
        }
        .mapControls {
            if deviceLocation != nil { MapUserLocationButton() }
            MapCompass()
            MapScaleView()
        }
        // MapKit's location button follows the person; its first use asks for access.
        .onChange(of: position.followsUserLocation) { _, followsPerson in
            if followsPerson { locationButtonWasUsed() }
        }
        .task(id: CameraInputs(configuration: cameraConfiguration, markerLayoutSignature: markerLayoutSignature, opening: opening,
                               width: Int(size.width), height: Int(size.height))) {
            positionCamera(size: size)
        }
        .onChange(of: newNoteFocus) { _, focus in if let focus { show(focus) } }
    }

    /// Moves the camera to a place found by name in the new-note card, a few streets around it.
    private func show(_ focus: PlaceSearchFocus) {
        let center = CLLocationCoordinate2D(latitude: focus.place.latitude, longitude: focus.place.longitude)
        withAnimation {
            position = .region(MKCoordinateRegion(center: center, latitudinalMeters: PlaceSearchFocus.shownSpanMeters,
                                                  longitudinalMeters: PlaceSearchFocus.shownSpanMeters))
        }
    }

    /// Asks for access the first time; granted, the map follows the person, refused, the camera
    /// goes back to where it was and the notice says how to turn access on.
    private func locationButtonWasUsed() {
        guard let deviceLocation else { return }
        let control = locationControl
        Task {
            switch await control.controlWasUsed(with: deviceLocation) {
            case .alreadyAllowed: break
            case .justAllowed: position = .userLocation(fallback: position.fallbackPosition ?? .automatic)
            case .refused: position = position.fallbackPosition ?? .automatic
            }
        }
    }

    private func tiledMap(_ tileTemplates: [BaseMapTileTemplate], size: CGSize) -> some View {
        var layoutHasher = Hasher()
        layoutHasher.combine(markerLayoutSignature)
        layoutHasher.combine(opening)
        layoutHasher.combine(Int(size.width))
        layoutHasher.combine(Int(size.height))
        return BaseTiledMapView(
            tileTemplates: tileTemplates,
            annotations: places.map { place in
                BaseMapMarkerAnnotation(memberPaths: place.markers.map(\.row.path), placeIndex: place.first.placeIndex,
                                        coordinate: place.first.coordinate, title: BaseMapPin.accessibilityName(of: place))
            },
            cameraTarget: cameraTarget(size: size),
            cameraConfiguration: cameraConfiguration,
            cameraLayout: layoutHasher.finalize(),
            cameraDistances: cameraDistances(for: size),
            selectedPath: $selectedPath,
            pinImage: { identifier, isSelected in pinImage(for: identifier, isSelected: isSelected) },
            markerLookSignature: markerLookSignature,
            locationControl: locationControl, deviceLocation: deviceLocation,
            newNotePin: newNote.map { _ in
                NotesMapNewNotePin(place: newNotePlace, centerRequest: 0, focus: newNoteFocus) { place in
                    selectedPath = nil
                    newNotePlace = place
                }
            },
            accent: accent, newNoteDropper: newNoteDropper)
        .overlay(alignment: .bottomTrailing) { tileSourceLabel(tileTemplates).padding(10) }
    }

    /// Where the tiles come from, since the map fetches them from there.
    private func tileSourceLabel(_ tileTemplates: [BaseMapTileTemplate]) -> some View {
        var hosts: [String] = []
        for tileTemplate in tileTemplates {
            guard let host = URL(string: tileTemplate.template.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host,
                  !hosts.contains(host) else { continue }
            hosts.append(host)
        }
        return Text("Map tiles: \(hosts.joined(separator: ", "))")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
    }

    private func pinImage(for identifier: PlacedNote.Identifier, isSelected: Bool) -> CGImage? {
        guard let place = places.first(where: { place in place.id == identifier }) else { return nil }
        let renderer = ImageRenderer(content: BaseMapPin(place: place, isSelected: isSelected, accent: accent))
        renderer.scale = displayScale
        return renderer.cgImage
    }

    // MARK: Camera

    private var cameraConfiguration: CameraConfiguration {
        CameraConfiguration(viewIdentifier: result.view.id, center: result.mapCenter, defaultZoom: options.defaultZoom)
    }

    /// Markers arriving or the view resizing refit the camera only until the person moves
    /// the map; another view or configured camera always places it again.
    private func positionCamera(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let configuration = cameraConfiguration
        if positionedCamera == configuration, position.positionedByUser || position.followsUserLocation { return }
        positionedCamera = configuration
        switch cameraTarget(size: size) {
        case .region(let region): position = .region(region)
        // With no markers, `.automatic` is MapKit's own opening region.
        case .fittingMarkers, .mapKitOpening: position = .automatic
        }
    }

    private func cameraTarget(size: CGSize) -> BaseMapCameraTarget {
        BaseMapCameraTarget.forView(center: result.mapCenter, defaultZoom: options.defaultZoom, markerCoordinates: markers.map(\.coordinate),
                                    opening: opening, size: size)
    }

    /// The average position of `coordinates`. Longitudes wrap at ±180°, so markers on both
    /// sides of the antimeridian average on it rather than on the far side of the globe.
    static func centerCoordinate(of coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D {
        guard !coordinates.isEmpty else { return CLLocationCoordinate2D(latitude: 0, longitude: 0) }
        let latitudes = coordinates.map(\.latitude)
        var longitudes = coordinates.map(\.longitude)
        if let westernmost = longitudes.min(), let easternmost = longitudes.max(), easternmost - westernmost > 180 {
            longitudes = longitudes.map { longitude in longitude < 0 ? longitude + 360 : longitude }
        }
        let meanLongitude = longitudes.reduce(0, +) / Double(longitudes.count)
        return CLLocationCoordinate2D(latitude: latitudes.reduce(0, +) / Double(latitudes.count),
                                      longitude: meanLongitude > 180 ? meanLongitude - 360 : meanLongitude)
    }

    private static func metersPerPoint(zoom: Double, latitude: Double) -> Double {
        metersPerPointAtZoomZero * cos(latitude * .pi / 180) / pow(2, zoom)
    }

    /// The region a web map shows at `zoom` in a view of `size`. MapKit rejects a region
    /// wider than the globe, which a low zoom in a large view reaches, so the span stops there.
    static func region(center: CLLocationCoordinate2D, zoom: Double, size: CGSize) -> MKCoordinateRegion {
        let scale = metersPerPoint(zoom: zoom, latitude: center.latitude)
        let span = MKCoordinateRegion(center: center, latitudinalMeters: scale * size.height, longitudinalMeters: scale * size.width).span
        let latitudeDelta = span.latitudeDelta.isFinite ? min(span.latitudeDelta, maximumLatitudeDelta) : maximumLatitudeDelta
        let longitudeDelta = span.longitudeDelta.isFinite ? min(span.longitudeDelta, maximumLongitudeDelta) : maximumLongitudeDelta
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
    }

    static let maximumLatitudeDelta: CLLocationDegrees = 180
    static let maximumLongitudeDelta: CLLocationDegrees = 360

    /// `minZoom` and `maxZoom` become camera distance limits.
    private func cameraBounds(for size: CGSize) -> MapCameraBounds {
        let distances = cameraDistances(for: size)
        return MapCameraBounds(minimumDistance: distances.lowerBound, maximumDistance: distances.upperBound)
    }

    private func cameraDistances(for size: CGSize) -> ClosedRange<CLLocationDistance> {
        Self.cameraDistances(for: size, minimumZoom: options.minimumZoom, maximumZoom: options.maximumZoom)
    }

    /// The nearest camera distance is never under 50 meters, and the farthest never under the nearest:
    /// a range whose lower end is above its upper end traps, as a high minimum zoom made it.
    static func cameraDistances(for size: CGSize, minimumZoom: Double, maximumZoom: Double) -> ClosedRange<CLLocationDistance> {
        let viewHeight = max(Double(size.height), 100)
        let closestDistance = metersPerPoint(zoom: maximumZoom, latitude: 0) * viewHeight
        let farthestDistance = metersPerPoint(zoom: max(minimumZoom, 0), latitude: 0) * viewHeight
        let nearestAllowedDistance = max(closestDistance, 50)
        return nearestAllowedDistance...max(farthestDistance, nearestAllowedDistance * 2)
    }

    // MARK: Markers

    /// The card of the selected note's place, which pages through the notes there; the page shown is the selection.
    private func callout(for place: Place) -> some View {
        let pageNumber = Binding<Int>(
            get: { place.markers.firstIndex { marker in marker.row.path == selectedPath } ?? 0 },
            set: { number in selectedPath = place.markers[min(max(number, 0), place.markers.count - 1)].row.path })
        return BaseMapMarkerCard(rows: place.markers.map(\.row), pageNumber: pageNumber, columns: result.columns, actions: actions,
                                 accent: accent, iconChoice: { number in iconChoice(for: place.markers[number]) },
                                 close: { selectedPath = nil })
    }

    /// Whether the card offers Icon… for the marker's note, or says where this map's icons come from.
    private func iconChoice(for marker: Marker) -> BaseMapMarkerCard.IconChoice {
        guard let markerIconChange else { return .none }
        switch BaseMarkerIconTarget(markerIconProperty: options.markerIconProperty) {
        case .noteProperty:
            guard markerIconChange.canChange(marker.row.path) else { return .none }
            return .choose {
                iconPickerRequest = NoteIconPickerRequest(currentIcon: marker.icon, notePath: marker.row.path)
            }
        case .derived(let property):
            return .derived(fromColumnNamed: result.columns.first { column in column.property == property }?.displayName ?? property.name)
        }
    }

    @ViewBuilder private var notices: some View {
        let missingCount = result.displayedCount - markers.count { marker in marker.placeIndex == 0 }
        VStack(alignment: .leading, spacing: 6) {
            if let refusal = locationControl.refusal {
                MapLocationRefusalNotice(refusal: refusal) { locationControl.dismissRefusal() }
                    .modifier(MapLocationAccessRecheck(control: locationControl))
            }
            if options.coordinatesProperty == nil {
                noticeLabel("Choose a coordinates property for this map in the base file.", systemImage: "mappin.slash")
            } else if missingCount > 0 {
                noticeLabel("\(missingCount) \(missingCount == 1 ? "file has" : "files have") no valid coordinates", systemImage: "mappin.slash")
            }
            switch background {
            case .style?:
                noticeLabel("This map's background is a map style, which Graphite can't draw; showing Apple Maps.", systemImage: "map")
            case .unusableTiles?:
                noticeLabel("This map's tiles need a web address with {z}, {x} and {y}; showing Apple Maps.", systemImage: "map")
            case .rasterTiles?, nil:
                EmptyView()
            }
        }
    }

    private func noticeLabel(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
    }
}

// MARK: Pick on Map's map (PlacePicker)

/// MapKit's map view with one pin: a tap or a click moves it there, a drag moves it, and each move sets `place`.
@MainActor
struct PlacePickerMapView {
    @Binding var place: BaseCoordinate?
    let startingPlace: BaseCoordinate?
    let framedPlaces: [BaseCoordinate]
    let accent: Color
    /// A place found by search: the pin moves there and the map shows it, once per request.
    var focus: PlaceSearchFocus? = nil
    /// How much of the map a starting place shows around it, in meters.
    private static let startingSpan: CLLocationDistance = 2_000

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: PlacePickerMapView
        let pin = MKPointAnnotation()
        var hasPlacedCamera = false
        var shownFocus: PlaceSearchFocus?

        init(parent: PlacePickerMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            guard annotation === pin else { return nil }
            let pinView = MKMarkerAnnotationView(annotation: pin, reuseIdentifier: nil)
            pinView.isDraggable = true
            pinView.markerTintColor = PlatformMapColor(parent.accent)
            #if canImport(UIKit)
            pinView.accessibilityLabel = "Pin"
            #else
            pinView.setAccessibilityLabel("Pin")
            #endif
            return pinView
        }

        func mapView(_ mapView: MKMapView, annotationView view: MKAnnotationView, didChange newState: MKAnnotationView.DragState,
                     fromOldState oldState: MKAnnotationView.DragState) {
            guard newState == .ending || newState == .canceling else { return }
            view.dragState = .none
            parent.place = BaseCoordinate(pin.coordinate)
        }

        /// A tap or a click on the map moves the pin there; one on the pin is the pin's own.
        @objc func mapWasTapped(_ recognizer: PlatformTapRecognizer) {
            guard let mapView = recognizer.view as? MKMapView else { return }
            let point = recognizer.location(in: mapView)
            if let pinView = mapView.view(for: pin), pinView.frame.contains(point) { return }
            move(to: mapView.convert(point, toCoordinateFrom: mapView), on: mapView)
        }

        func move(to coordinate: CLLocationCoordinate2D, on mapView: MKMapView) {
            guard let place = BaseCoordinate(coordinate) else { return }
            pin.coordinate = coordinate
            if !mapView.annotations.contains(where: { annotation in annotation === pin }) { mapView.addAnnotation(pin) }
            parent.place = place
        }

        /// Opens on the starting place, else frames `framedPlaces`, else leaves MapKit's own opening region; once. The
        /// placed notes are read after the picker opens, so they are still framed when they come later, until a pin is down.
        func placeCamera(on mapView: MKMapView) {
            guard !hasPlacedCamera, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
            if let startingPlace = parent.startingPlace {
                hasPlacedCamera = true
                let center = CLLocationCoordinate2D(latitude: startingPlace.latitude, longitude: startingPlace.longitude)
                pin.coordinate = center
                mapView.addAnnotation(pin)
                mapView.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: PlacePickerMapView.startingSpan,
                                                     longitudinalMeters: PlacePickerMapView.startingSpan), animated: false)
            } else if parent.place != nil {
                hasPlacedCamera = true
            } else if !parent.framedPlaces.isEmpty {
                hasPlacedCamera = true
                let coordinates = parent.framedPlaces.map { place in CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude) }
                let framed = MKMapRect(framing: coordinates, smallestSpan: PlacePickerMapView.startingSpan * 5)
                mapView.setVisibleMapRect(framed, edgePadding: PlatformEdgeInsets(top: 40, left: 40, bottom: 40, right: 40), animated: false)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private func makeMapView(context: Context) -> BaseLaidOutMapView {
        let mapView = BaseLaidOutMapView()
        mapView.delegate = context.coordinator
        #if canImport(UIKit)
        mapView.accessibilityIdentifier = "PlacePickerMap"
        #else
        mapView.setAccessibilityIdentifier("PlacePickerMap")
        #endif
        let coordinator = context.coordinator
        mapView.didLayOut = { [weak mapView, weak coordinator] in
            guard let mapView, let coordinator else { return }
            coordinator.placeCamera(on: mapView)
        }
        let tap = PlatformTapRecognizer(target: coordinator, action: #selector(Coordinator.mapWasTapped(_:)))
        mapView.addGestureRecognizer(tap)
        return mapView
    }

    private func update(_ mapView: BaseLaidOutMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.placeCamera(on: mapView)
        if let focus, coordinator.shownFocus != focus {
            coordinator.shownFocus = focus
            coordinator.hasPlacedCamera = true
            let center = CLLocationCoordinate2D(latitude: focus.place.latitude, longitude: focus.place.longitude)
            // The picker set its place with the focus; writing the binding again during an update would warn.
            coordinator.pin.coordinate = center
            if !mapView.annotations.contains(where: { annotation in annotation === coordinator.pin }) { mapView.addAnnotation(coordinator.pin) }
            mapView.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: Self.startingSpan, longitudinalMeters: Self.startingSpan),
                              animated: true)
        }
    }
}

#if canImport(UIKit)
typealias PlatformTapRecognizer = UITapGestureRecognizer
extension PlacePickerMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateUIView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#else
typealias PlatformTapRecognizer = NSClickGestureRecognizer
extension PlacePickerMapView: NSViewRepresentable {
    func makeNSView(context: Context) -> BaseLaidOutMapView { makeMapView(context: context) }
    func updateNSView(_ mapView: BaseLaidOutMapView, context: Context) { update(mapView, context: context) }
}
#endif

// MARK: The place search (PlaceSearchField)

/// The places Apple's Maps suggests as a name is typed, in Pick on Map and the new-note card: businesses such as
/// restaurants, landmarks and addresses, near the map's place first. MapKit's completer answers each change of the text
/// at once, as the search field of the Maps app does; a suggestion chosen is then looked up for its exact place.
@MainActor @Observable
final class PlaceSuggestions: NSObject, MKLocalSearchCompleterDelegate {
    /// One suggestion: its name and, when MapKit has one, its address or area.
    struct Suggestion: Identifiable, Hashable {
        let title: String
        let detail: String?
        var id: String { title + "\u{0}" + (detail ?? "") }
    }

    /// The most suggestions listed next to the field.
    static let maximumSuggestions = 8
    /// How far around the map's place suggestions are looked for first, in meters.
    private static let nearbySpanMeters: CLLocationDistance = 50_000

    private(set) var suggestions: [Suggestion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    /// MapKit's completions behind the suggestions shown, by suggestion.
    @ObservationIgnored private var completions: [String: MKLocalSearchCompletion] = [:]

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    /// Suggests places for `text`, near `place` first; an empty text suggests nothing.
    func suggest(for text: String, near place: BaseCoordinate?) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return clear() }
        if let place {
            completer.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                                                  latitudinalMeters: Self.nearbySpanMeters, longitudinalMeters: Self.nearbySpanMeters)
        }
        completer.queryFragment = query
    }

    /// Takes the suggestions away and stops the search under way.
    func clear() {
        completer.cancel()
        completions = [:]
        suggestions = []
    }

    /// The place of `suggestion`; nil when it is no longer listed, or when the lookup fails or there is no network.
    func place(of suggestion: Suggestion) async -> FoundPlace? {
        guard let completion = completions[suggestion.id] else { return nil }
        let response = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start() // Failing leaves the list to try again.
        guard let mapItem = response?.mapItems.first, let place = BaseCoordinate(mapItem.location.coordinate) else { return nil }
        return FoundPlace(name: mapItem.name ?? suggestion.title, place: place)
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // MapKit calls its delegate on the queue the completer was used on: the main one. The results are read from
        // this object's own completer there, which is the one calling.
        MainActor.assumeIsolated { show(self.completer.results) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        // No network or nothing found: no error to show, the list just stays empty.
        MainActor.assumeIsolated { show([]) }
    }

    private func show(_ results: [MKLocalSearchCompletion]) {
        completions = [:]
        suggestions = results.prefix(Self.maximumSuggestions).compactMap { completion in
            let suggestion = Suggestion(title: completion.title, detail: completion.subtitle.isEmpty ? nil : completion.subtitle)
            guard completions[suggestion.id] == nil else { return nil } // The same name and address twice is listed once.
            completions[suggestion.id] = completion
            return suggestion
        }
    }
}
