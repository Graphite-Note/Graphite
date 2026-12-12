/**
 * File: UiMapPinsTests.swift
 * --------------------------
 * Layer: Tests
 * Description: Map pins on the Mac (Docs/Map-pins-todo.md sections 1 and 2): a place written into a closed and an open
 *              note, a note made at a place, a marker's Move Pin, the map's right-click New Note Here dropping the
 *              new-note pin, and the picker's pin setting the place chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

#if os(macOS)
import AppKit
import MapKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class UiMapPinsTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!
    private var windows: [NSWindow] = []
    private let lausanne = "---\ncoordinates: \"46.5197, 6.6323\"\n---\n# Lausanne\n"
    private let tower = BaseCoordinate(latitude: 48.85837, longitude: 2.294481)!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "MapPinsVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        try write(lausanne, to: "Lausanne.md")
        try write("# Unplaced\nText.\n", to: "Unplaced.md")
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    func testTheWorkspaceWritesAPlaceIntoAClosedNoteInTheFormItHas() async throws {
        let workspace = try await makeWorkspace()
        await workspace.setPlace(tower, ofNoteAt: try VaultPath("Lausanne.md"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(at: "Lausanne.md"), "---\ncoordinates: 48.85837, 2.294481\n---\n# Lausanne\n", "Text stays text.")
        await workspace.setPlace(tower, ofNoteAt: try VaultPath("Unplaced.md"))
        XCTAssertEqual(try text(at: "Unplaced.md"), "---\ncoordinates:\n  - \"48.85837\"\n  - \"2.294481\"\n---\n# Unplaced\nText.\n")
    }

    func testTheWorkspaceWritesAPlaceIntoAnOpenNoteThroughItsSession() async throws {
        let workspace = try await makeWorkspace()
        let path = try VaultPath("Unplaced.md")
        _ = await workspace.open(path)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: path))
        await workspace.setPlace(tower, ofNoteAt: path)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(session.text.hasPrefix("---\ncoordinates:\n  - \"48.85837\"\n"), session.text)
        try await waitUntil("the note is saved") { (try? self.text(at: "Unplaced.md").contains("2.294481")) == true }
    }

    func testANoteMadeAtAPlaceHasItIsNumberedWhenTakenAndOpens() async throws {
        let workspace = try await makeWorkspace()
        let failure = await workspace.createNote(named: "Lausanne", placedAt: tower)
        XCTAssertNil(failure)
        XCTAssertEqual(try text(at: "Lausanne 1.md"), "---\ncoordinates:\n  - \"48.85837\"\n  - \"2.294481\"\n---\n", "A taken name gets a number.")
        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "Lausanne 1.md", "The new note opens.")
        let untitledFailure = await workspace.createNote(named: "  ", placedAt: tower)
        XCTAssertNil(untitledFailure)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Untitled.md").path), "An empty name is Untitled.")
        let refusal = await workspace.createNote(named: "a:b", placedAt: tower)
        XCTAssertNotNil(refusal, "A name a file cannot have is explained.")
    }

    func testAMarkersMenuOffersMovePinAndTheMapsRightClickDropsTheNewNotePin() async throws {
        let workspace = try await makeWorkspace()
        let path = try VaultPath("Lausanne.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        let (mapView, window) = try await show(LocalMapPanel(session: session, workspace: workspace))
        var marker: PlacedNoteMarkerView?
        try await waitUntil("Lausanne's marker is drawn") {
            marker = mapView.annotations.first { annotation in annotation is PlacedNoteAnnotation }.flatMap { note in mapView.view(for: note) } as? PlacedNoteMarkerView
            return marker != nil
        }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let markerMenu = try XCTUnwrap(try XCTUnwrap(marker).menu(for: event))
        XCTAssertEqual(markerMenu.items.map(\.title), ["Open Note", "Icon…", "Move Pin…"])
        markerMenu.performActionForItem(at: 2)
        try await waitUntil("Pick on Map opens") { window.attachedSheet != nil || window.childWindows?.isEmpty == false }

        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        let emptyPoint = CGPoint(x: 20, y: 20)
        let mapMenu = try XCTUnwrap(coordinator.newNoteMenu(at: emptyPoint, on: mapView))
        XCTAssertEqual(mapMenu.items.map(\.title), ["New Note Here"])
        mapMenu.performActionForItem(at: 0)
        try await waitUntil("the new-note pin is on the map") { mapView.annotations.contains { annotation in annotation is NewNotePinAnnotation } }
        let pin = try XCTUnwrap(mapView.annotations.first { annotation in annotation is NewNotePinAnnotation })
        let expected = mapView.convert(emptyPoint, toCoordinateFrom: mapView)
        XCTAssertEqual(pin.coordinate.latitude, expected.latitude, accuracy: 0.000_01)
        XCTAssertEqual(pin.coordinate.longitude, expected.longitude, accuracy: 0.000_01)
    }

    func testThePickersPinSetsThePlaceChosen() async throws {
        let chosen = ChosenPlace()
        let (mapView, _) = try await show(PickerHost(chosen: chosen, startingPlace: tower))
        try await waitUntil("the pin is at the starting place") { mapView.annotations.contains { annotation in annotation is MKPointAnnotation } }
        let coordinator = try XCTUnwrap(mapView.delegate as? PlacePickerMapView.Coordinator)
        coordinator.move(to: CLLocationCoordinate2D(latitude: 46.5197, longitude: 6.6323), on: mapView)
        try await waitUntil("the place is set") { chosen.place == BaseCoordinate(latitude: 46.5197, longitude: 6.6323) }
        XCTAssertEqual(mapView.annotations.filter { annotation in annotation is MKPointAnnotation }.count, 1, "One pin, moved.")
    }

    func testAPickerWithNoPlaceFramesThePlacedNotesThatComeLaterAndOneShowsItsSurroundings() async throws {
        let chosen = ChosenPlace()
        let framed = FramedPlaces()
        let (mapView, _) = try await show(PickerHost(chosen: chosen, startingPlace: nil, framed: framed))
        framed.places = [tower]
        try await waitUntil("the placed note is framed") {
            abs(mapView.region.center.latitude - tower.latitude) < 0.01 && abs(mapView.region.center.longitude - tower.longitude) < 0.01
        }
        XCTAssertGreaterThan(mapView.region.span.latitudeDelta, 0.02, "One place shows kilometres around it, not the closest zoom.")
        XCTAssertNil(chosen.place, "Framing drops no pin.")
    }

    // MARK: Helpers

    @Observable final class ChosenPlace { var place: BaseCoordinate? }
    /// The vault's placed notes, which the picker reads after it opens.
    @Observable final class FramedPlaces { var places: [BaseCoordinate] = [] }

    private struct PickerHost: View {
        let chosen: ChosenPlace
        let startingPlace: BaseCoordinate?
        var framed = FramedPlaces()
        var body: some View {
            PlacePickerMapView(place: Binding(get: { chosen.place }, set: { place in chosen.place = place }), startingPlace: startingPlace,
                               framedPlaces: framed.places, accent: .blue)
        }
    }

    private func write(_ text: String, to relativePath: String) throws {
        try Data(text.utf8).write(to: vault.appendingPathComponent(relativePath))
    }

    private func text(at relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func makeWorkspace() async throws -> WorkspaceModel {
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = store
        workspace.index = index
        await workspace.refreshDirectory()
        return workspace
    }

    private func show(_ view: some View) async throws -> (MKMapView, NSWindow) {
        // Closable: a window without a close button answers a close with the alert sound.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        windows.append(window)
        var mapView: MKMapView?
        try await waitUntil("the map is shown") {
            mapView = Self.firstMapView(in: window.contentView)
            return mapView != nil
        }
        return (try XCTUnwrap(mapView), window)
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
#endif
