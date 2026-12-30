/**
 * File: UiMapPlaceGroupsTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Notes at the same place on a map (Docs/iPhone-UX-todo.md section 22): a base's map draws one pin per
 *              place in the base's order, its tiled map selects that pin for any of its notes, and the vault's and the
 *              sidebar's maps open the place's card, rather than zooming, for a group that no zoom parts, the open note
 *              grouped with the notes at its place only.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import MapKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class UiMapPlaceGroupsTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    // MARK: A base's map

    func testABasesMapDrawsOnePinPerPlaceInTheBasesOrder() throws {
        let map = BaseMapView(result: try placesResult(), actions: inertActions, vaultPlaces: { [] })
        XCTAssertEqual(map.markers.count, 5, "Every note keeps its marker.")
        XCTAssertEqual(map.places.map { place in place.markers.map(\.row.path.stem) },
                       [["Bakery photos", "Bakery review", "Opening day"], ["Bakery"], ["Library"]],
                       "Notes at one place, even with coordinates written with fewer digits, are one pin, in the base's order "
                       + "(by path: \"Bakery photos.md\" comes before \"Bakery.md\").")
        XCTAssertEqual(BaseMapPin.accessibilityName(of: map.places[0]), "Bakery photos and 2 other notes here")
        XCTAssertEqual(BaseMapPin.accessibilityName(of: map.places[2]), "Library")
    }

    /// Written as pairs of numbers, or as one text each.
    func testANoteWithSeveralPlacesHasAPinAtEach() throws {
        let definition = try BaseDefinition.parse("views:\n  - type: map\n    name: Map\n    order: [file.name]\n    coordinates: note.coordinates\n")
        let records = try [("Bakery.md", "coordinates: [46.5200, 6.5668]"),
                           ("Walk.md", "coordinates: [\"46.5200\", \"6.5668\", \"46.5218\", \"6.5668\"]"),
                           ("Trip.md", "coordinates: [\"46.5300, 6.5668\", \"46.53001, 6.5668\"]")].map { name, yaml in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: yaml)))
        }
        let result = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)

        let map = BaseMapView(result: result, actions: inertActions, vaultPlaces: { [] })

        XCTAssertEqual(map.markers.count, 5)
        XCTAssertEqual(Set(map.markers.map(\.id)).count, 5, "Each place is a marker of its own.")
        XCTAssertEqual(map.places.map { place in place.markers.map(\.row.path.stem) }, [["Bakery", "Walk"], ["Trip"], ["Walk"]],
                       "A note with two places a metre apart is in their pin's card once.")
    }

    func testThePagersPositionCountsFromOne() {
        XCTAssertEqual(MapPlaceCardPager<EmptyView>.positionText(pageNumber: 0, count: 3), "1 of 3")
        XCTAssertEqual(MapPlaceCardPager<EmptyView>.positionText(pageNumber: 2, count: 3), "3 of 3")
    }

    /// The card stays open on its third page when another place, of two notes, is chosen.
    func testACardMovedToAPlaceWithFewerNotesAsksOnlyForNotesItHas() {
        var askedPages: [Int] = []
        let pager = MapPlaceCardPager(count: 2, pageNumber: .constant(2)) { number in
            askedPages.append(number)
            return Text("Note \(number)")
        }

        _ = NSHostingView(rootView: pager.frame(width: 300)).fittingSize

        // The last page, and the one before it once the card has measured itself.
        XCTAssertTrue(askedPages.contains(1))
        XCTAssertTrue(askedPages.allSatisfy { number in (0..<2).contains(number) }, "\(askedPages)")
    }

    func testATiledMapsPinIsSelectedForAnyOfItsNotesAndStaysOnePin() async throws {
        let shop = CLLocationCoordinate2D(latitude: 46.5191, longitude: 6.5668)
        let paths = try ["Bakery photos.md", "Bakery review.md", "Opening day.md"].map { path in try VaultPath(path) }
        var selectedPath: VaultPath? = paths[1]
        var pinsDrawn: [(VaultPath, Bool)] = []
        let selection = Binding(get: { selectedPath }, set: { path in selectedPath = path })
        let mapView = try await show(BaseTiledMapView(
            tileTemplates: [], annotations: [BaseMapMarkerAnnotation(memberPaths: paths, coordinate: shop, title: "Bakery photos and 2 other notes here")],
            cameraTarget: .region(MKCoordinateRegion(center: shop, latitudinalMeters: 2_000, longitudinalMeters: 2_000)),
            cameraConfiguration: 1, cameraLayout: 1, cameraDistances: 50...1_000_000, selectedPath: selection,
            pinImage: { identifier, isSelected in
                pinsDrawn.append((identifier.path, isSelected))
                return nil
            }, locationControl: MapUserLocationControl(), deviceLocation: nil))

        let marker = try XCTUnwrap(mapView.annotations.compactMap { annotation in annotation as? BaseMapMarkerAnnotation }.first)
        XCTAssertEqual(mapView.annotations.filter { annotation in annotation is BaseMapMarkerAnnotation }.count, 1)
        try await waitUntil("the place's pin is selected for its second note") { mapView.selectedAnnotations.contains { annotation in annotation === marker } }
        XCTAssertTrue(pinsDrawn.contains { path, isSelected in path == paths[0] && isSelected }, "The pin is the first note's, drawn selected.")
        XCTAssertEqual(selectedPath, paths[1], "Selecting the pin keeps the card's page: the second note stays selected.")
        XCTAssertTrue(marker.stands(for: paths[2]))
        XCTAssertFalse(marker.stands(for: try VaultPath("Library.md")))
        XCTAssertFalse(marker.stands(for: nil))
    }

    /// A note gaining or losing a place draws the markers again, and MapKit reports the selected one deselected as it is
    /// taken off the map: the open card closed.
    func testATiledMapKeepsItsCardWhenTheNotesChange() async throws {
        let model = TiledMapModel(paths: [try VaultPath("Bakery.md"), try VaultPath("Library.md")])
        let mapView = try await show(TiledMapHost(model: model))
        func marker(of path: VaultPath) -> BaseMapMarkerAnnotation? {
            mapView.annotations.compactMap { annotation in annotation as? BaseMapMarkerAnnotation }.first { marker in marker.path == path }
        }
        func isSelected(_ path: VaultPath) -> Bool {
            mapView.selectedAnnotations.contains { annotation in (annotation as? BaseMapMarkerAnnotation)?.path == path }
        }
        let bakery = try VaultPath("Bakery.md"), school = try VaultPath("School.md")
        try await waitUntil("the markers are on the map") { marker(of: bakery) != nil }
        mapView.selectAnnotation(try XCTUnwrap(marker(of: bakery)), animated: false)
        try await waitUntil("the card is open") { model.selectedPath == bakery }

        model.paths.append(school)
        try await waitUntil("the new note is on the map") { marker(of: school) != nil }
        try await waitUntil("the marker is selected again") { isSelected(bakery) }
        XCTAssertEqual(model.selectedPath, bakery, "The card stays open.")

        mapView.deselectAnnotation(try XCTUnwrap(marker(of: bakery)), animated: false)
        try await waitUntil("a click beside the marker still closes the card") { model.selectedPath == nil }
    }

    /// A note deleted, or that lost its coordinates, with its card open: its card opened by itself when the note came back.
    func testACardWhoseNoteLeavesTheMapStaysClosedWhenTheNoteComesBack() async throws {
        let model = BaseMapModel(result: try placesResult(mapTiles: "https://tiles.invalid/{z}/{x}/{y}.png"))
        let mapView = try await show(BaseMapHost(model: model, actions: inertActions))
        func marker(named title: String) -> BaseMapMarkerAnnotation? {
            mapView.annotations.compactMap { annotation in annotation as? BaseMapMarkerAnnotation }.first { marker in marker.title == title }
        }
        try await waitUntil("the markers are on the map") { marker(named: "Library") != nil }
        mapView.selectAnnotation(try XCTUnwrap(marker(named: "Library")), animated: false)

        model.result = try placesResult(mapTiles: "https://tiles.invalid/{z}/{x}/{y}.png", leavingOut: "Library.md")
        try await waitUntil("the note is off the map") { marker(named: "Library") == nil }
        model.result = try placesResult(mapTiles: "https://tiles.invalid/{z}/{x}/{y}.png")
        try await waitUntil("the note is back") { marker(named: "Library") != nil }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(mapView.selectedAnnotations.isEmpty)
    }

    // MARK: The vault's and the sidebar's maps

    func testAGroupNoZoomPartsOpensItsCardAndAWiderGroupZooms() throws {
        var shownPlaces: [[String]] = []
        var openedNotes: [String] = []
        let notes = try placedNotes()
        let map = NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue,
                               open: { path in openedNotes.append(path.stem) }, fitRequest: 0, locationControl: MapUserLocationControl(),
                               deviceLocation: nil, showPlace: { paths in shownPlaces.append(paths.map(\.stem)) })
        let coordinator = map.makeCoordinator()
        coordinator.groupNotesByPlace(notes, title: { path in path.stem })
        let annotations = Dictionary(uniqueKeysWithValues: notes.map { note in (note.path.stem, PlacedNoteAnnotation(note: note, title: note.path.stem)) })
        let mapView = MKMapView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))

        let shopGroup = MKClusterAnnotation(memberAnnotations: [annotations["Opening day"]!, annotations["Bakery review"]!])
        coordinator.mapView(mapView, didSelect: Self.annotationView(for: shopGroup))
        XCTAssertEqual(shownPlaces, [["Bakery photos", "Bakery review", "Opening day"]],
                       "A group at one place opens its card with every note there, the one drawn apart included, by title.")

        let townGroup = MKClusterAnnotation(memberAnnotations: [annotations["Bakery review"]!, annotations["Library"]!])
        XCTAssertNil(coordinator.notesAtOnePlace(in: townGroup), "Notes 300 m apart part when the map zooms in.")
        coordinator.mapView(mapView, didSelect: Self.annotationView(for: townGroup))
        XCTAssertEqual(shownPlaces.count, 1, "A wider group zooms in instead.")

        coordinator.mapView(mapView, didSelect: Self.annotationView(for: annotations["Bakery photos"]!))
        XCTAssertEqual(shownPlaces.last, ["Bakery photos", "Bakery review", "Opening day"],
                       "A note drawn on its own at a shared place, such as the highlighted one, opens the place's card too.")
        coordinator.mapView(mapView, didSelect: Self.annotationView(for: annotations["Library"]!))
        XCTAssertEqual(openedNotes, ["Library"], "A note alone at its place opens at a tap, as before.")
    }

    func testWithoutACardAGroupAtOnePlaceStillZoomsAndANoteOpens() throws {
        var openedNotes: [String] = []
        let notes = try placedNotes()
        let map = NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue,
                               open: { path in openedNotes.append(path.stem) }, fitRequest: 0, locationControl: MapUserLocationControl(),
                               deviceLocation: nil)
        let coordinator = map.makeCoordinator()
        coordinator.groupNotesByPlace(notes, title: { path in path.stem })
        let note = PlacedNoteAnnotation(note: notes[0], title: "Bakery review")
        coordinator.mapView(MKMapView(frame: CGRect(x: 0, y: 0, width: 400, height: 400)), didSelect: Self.annotationView(for: note))
        XCTAssertEqual(openedNotes, ["Bakery review"])
    }

    func testTheOpenNoteGroupsOnlyWithTheNotesAtItsPlace() throws {
        let notes = try placedNotes()
        let openNote = try VaultPath("Bakery review.md")
        let map = NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: openNote, accent: .blue, open: { _ in },
                               fitRequest: 0, locationControl: MapUserLocationControl(), deviceLocation: nil, showPlace: { _ in })
        let coordinator = map.makeCoordinator()
        coordinator.groupNotesByPlace(notes, title: { path in path.stem })
        var identifiers: [String: String?] = [:]
        var priorities: [String: MKFeatureDisplayPriority] = [:]
        for note in notes {
            let annotation = PlacedNoteAnnotation(note: note, title: note.path.stem)
            let markerView = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
            coordinator.style(markerView, for: annotation)
            identifiers[note.path.stem] = markerView.clusteringIdentifier
            priorities[note.path.stem] = markerView.displayPriority
        }
        XCTAssertEqual(identifiers["Bakery review"], identifiers["Bakery photos"], "The open note groups with the notes at its place.")
        XCTAssertEqual(identifiers["Bakery review"], identifiers["Opening day"])
        XCTAssertNotEqual(identifiers["Bakery review"], identifiers["Library"], "It groups with no other note, so it is never hidden.")
        XCTAssertEqual(priorities["Opening day"], .required)

        let lonelyMap = NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: try VaultPath("Library.md"), accent: .blue,
                                     open: { _ in }, fitRequest: 0, locationControl: MapUserLocationControl(), deviceLocation: nil)
        let lonelyCoordinator = lonelyMap.makeCoordinator()
        lonelyCoordinator.groupNotesByPlace(notes, title: { path in path.stem })
        let library = PlacedNoteAnnotation(note: notes[1], title: "Library")
        let libraryView = MKMarkerAnnotationView(annotation: library, reuseIdentifier: nil)
        lonelyCoordinator.style(libraryView, for: library)
        XCTAssertNil(libraryView.clusteringIdentifier, "An open note alone at its place stays its own pin, as before.")
    }

    func testTheSidebarsMapShowsThePlacesCardWhenItsGroupIsChosen() async throws {
        let notes = try placedNotes()
        let host = PlaceCardHost(notes: notes)
        let mapView = try await show(host)
        try await waitUntil("the notes are on the map") { mapView.annotations.contains { annotation in annotation is PlacedNoteAnnotation } }
        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        let atTheShop = mapView.annotations.compactMap { annotation in annotation as? PlacedNoteAnnotation }.filter { note in note.path.stem != "Library" }
        coordinator.mapView(mapView, didSelect: Self.annotationView(for: MKClusterAnnotation(memberAnnotations: atTheShop)))
        try await waitUntil("the place's card is shown") { host.model.shownPaths?.count == 3 }
    }

    // MARK: Helpers

    private var inertActions: BaseViewActions {
        BaseViewActions(openPath: { _ in }, openLink: { _ in }, editRequest: { _, _, _ in nil }, beginEditing: { _ in },
                        toggleCheckbox: { _, _ in }, requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(),
                        vaultRoot: URL(filePath: "/Map place test vault"), contentVersion: 0) // No picture is read.
    }

    /// A map view of five notes: three at a shop (one written with fewer digits, one 4 m away), the bakery's own note
    /// 100 m north, and a library 300 m north.
    private func placesResult(mapTiles: String? = nil, leavingOut missingNote: String? = nil) throws -> BaseQueryResult {
        let tilesLine = mapTiles.map { template in "    mapTiles: [\"\(template)\"]\n" } ?? ""
        let definition = try BaseDefinition.parse("views:\n  - type: map\n    name: Map\n    order: [file.name]\n    coordinates: note.coordinates\n" + tilesLine)
        let fixtures: [(String, String)] = [
            ("Bakery.md", "coordinates: [46.5200, 6.5668]"),
            ("Bakery photos.md", "coordinates: [46.51910, 6.56680]"),
            ("Bakery review.md", "coordinates: \"46.5191, 6.5668\""),
            ("Library.md", "coordinates: [46.5218, 6.5668]"),
            ("Opening day.md", "coordinates: [46.51913, 6.56682]"),
        ]
        let records = try fixtures.filter { name, _ in name != missingNote }.map { name, yaml in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: yaml)))
        }
        return BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
    }

    /// Three notes at one shop, in no particular order, and a library 300 m away.
    private func placedNotes() throws -> [PlacedNote] {
        try [("Bakery review.md", 46.5191, 6.5668), ("Library.md", 46.5218, 6.5668), ("Opening day.md", 46.51913, 6.56682),
             ("Bakery photos.md", 46.51910, 6.56680)].map { path, latitude, longitude in
            PlacedNote(path: try VaultPath(path), coordinate: try XCTUnwrap(BaseCoordinate(latitude: latitude, longitude: longitude)))
        }
    }

    private static func annotationView(for annotation: any MKAnnotation) -> MKAnnotationView {
        MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
    }

    private func show(_ view: some View) async throws -> MKMapView {
        // Closable: a window without a close button answers a close with the alert sound.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 600, height: 500))
        window.showInvisibly()
        windows.append(window)
        var mapView: MKMapView?
        try await waitUntil("the map is shown") {
            mapView = Self.firstMapView(in: window.contentView)
            return mapView.map { mapView in mapView.bounds.width > 0 } ?? false
        }
        return try XCTUnwrap(mapView)
    }

    private static func firstMapView(in view: NSView?) -> MKMapView? {
        guard let view else { return nil }
        if let mapView = view as? MKMapView { return mapView }
        for subview in view.subviews {
            if let mapView = firstMapView(in: subview) { return mapView }
        }
        return nil
    }
}

/// The notes of a tiled map and the one whose card is open.
@MainActor @Observable
private final class TiledMapModel {
    var paths: [VaultPath]
    var selectedPath: VaultPath?
    init(paths: [VaultPath]) { self.paths = paths }
}

/// A base's tiled map without tiles, its notes 1 km apart.
private struct TiledMapHost: View {
    @Bindable var model: TiledMapModel
    @State private var locationControl = MapUserLocationControl()

    var body: some View {
        BaseTiledMapView(
            tileTemplates: [], annotations: model.paths.enumerated().map { position, path in
                BaseMapMarkerAnnotation(path: path, coordinate: CLLocationCoordinate2D(latitude: 46.51 + Double(position) * 0.01, longitude: 6.56), title: path.stem)
            },
            cameraTarget: .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.52, longitude: 6.56), latitudinalMeters: 6_000, longitudinalMeters: 6_000)),
            cameraConfiguration: 1, cameraLayout: 1, cameraDistances: 50...1_000_000, selectedPath: $model.selectedPath,
            pinImage: { _, _ in nil }, locationControl: locationControl, deviceLocation: nil)
    }
}

/// The notes a base's map shows.
@MainActor @Observable
private final class BaseMapModel {
    var result: BaseQueryResult
    init(result: BaseQueryResult) { self.result = result }
}

private struct BaseMapHost: View {
    let model: BaseMapModel
    let actions: BaseViewActions

    var body: some View { BaseMapView(result: model.result, actions: actions, vaultPlaces: { [] }) }
}

/// What the hosted map's card shows, read by the test.
@MainActor @Observable
private final class PlaceCardModel {
    var shownPaths: [VaultPath]?
}

/// A notes map whose chosen place shows its card, as the sidebar's map does.
private struct PlaceCardHost: View {
    let notes: [PlacedNote]
    let model = PlaceCardModel()
    @State private var locationControl = MapUserLocationControl()

    var body: some View {
        NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { _ in }, fitRequest: 0,
                     locationControl: locationControl, deviceLocation: nil, showPlace: { paths in model.shownPaths = paths })
        .overlay(alignment: .bottom) {
            if let shownPaths = model.shownPaths {
                NotesMapPlaceCard(paths: shownPaths, title: { path in path.stem }, open: { _ in }, close: { model.shownPaths = nil })
            }
        }
    }
}
#endif
