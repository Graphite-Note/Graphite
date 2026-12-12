/**
 * File: MapPinsHostedTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Map pins on the iPad (Docs/Map-pins-todo.md sections 1 and 2): the vault's map shown with its hint when no
 *              note has a place (seen in its screenshot), a long press installed on the map, the new-note pin dropped at a point away from a
 *              marker with its card, a marker's point keeping the marker's own menu, and Pick on Map's tap installed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import MapKit
import GraphiteCore
import GraphiteApple
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class MapPinsHostedTests: XCTestCase {
    private var windows: [UIWindow] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        try await super.tearDown()
    }

    func testAnEmptyVaultShowsTheMapWithItsHintAndAPointDropsTheNewNotePinWithItsCard() async throws {
        let workspace = try await makeWorkspace(files: ["Unplaced.md": "# Unplaced\n"])
        let controller = try host(VaultMapScreen(workspace: workspace))
        let mapView = try await mapView(in: controller)
        XCTAssertTrue(mapView.gestureRecognizers?.contains { recognizer in recognizer is UILongPressGestureRecognizer } == true,
                      "A long press can drop a pin.")
        attachScreenshot(of: controller, named: "Empty vault map with its hint")

        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        let point = CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY)
        XCTAssertFalse(coordinator.isOnMarker(point, of: mapView))
        coordinator.dropNewNotePin(at: point, on: mapView)
        try await waitUntil("the new-note pin on the map") { mapView.annotations.contains { annotation in annotation is NewNotePinAnnotation } }
        attachScreenshot(of: controller, named: "New-note pin and its card on an empty vault map")

        let pin = try XCTUnwrap(mapView.annotations.first { annotation in annotation is NewNotePinAnnotation })
        let place = try XCTUnwrap(BaseCoordinate(pin.coordinate))
        let failure = await workspace.createNote(named: "Picnic", placedAt: place)
        XCTAssertNil(failure)
        let text = try String(contentsOf: try XCTUnwrap(workspace.folderAccess?.root).appendingPathComponent("Picnic.md"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("---\ncoordinates:\n"), text)
        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "Picnic.md", "The new note opens.")
    }

    func testAMarkersPointKeepsItsMenuAndOffersMovePin() async throws {
        let workspace = try await makeWorkspace(files: ["Lausanne.md": "---\ncoordinates: \"46.5197, 6.6323\"\n---\n# Lausanne\n"])
        let controller = try host(VaultMapScreen(workspace: workspace))
        let mapView = try await mapView(in: controller)
        var marker: PlacedNoteMarkerView?
        try await waitUntil("Lausanne's marker") {
            marker = mapView.annotations.first { annotation in annotation is PlacedNoteAnnotation }.flatMap { note in mapView.view(for: note) } as? PlacedNoteMarkerView
            return marker?.window != nil && marker?.isHidden == false
        }
        let markerView = try XCTUnwrap(marker)
        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        XCTAssertTrue(coordinator.isOnMarker(markerView.convert(CGPoint(x: markerView.bounds.midX, y: markerView.bounds.midY), to: mapView), of: mapView),
                      "A long press on a marker is the marker's own: \(markerView.frame), hidden \(markerView.isHidden), in \(String(describing: markerView.superview))")
        XCTAssertNotNil(markerView.menuActions?.movePin, "The marker's menu offers Move Pin.")
        XCTAssertTrue(markerView.accessibilityCustomActions?.map(\.name).contains("Move Pin…") == true)
    }

    func testThePickersMapTakesATapAndItsPinSetsThePlace() async throws {
        let chosen = ChosenPlace()
        let start = try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323))
        let controller = try host(PlacePickerMapView(place: Binding(get: { chosen.place }, set: { place in chosen.place = place }), startingPlace: start,
                                                     framedPlaces: [], accent: .blue))
        let mapView = try await mapView(in: controller)
        XCTAssertTrue(mapView.gestureRecognizers?.contains { recognizer in recognizer is UITapGestureRecognizer } == true)
        try await waitUntil("the pin at the starting place") { mapView.annotations.contains { annotation in annotation is MKPointAnnotation } }
        let coordinator = try XCTUnwrap(mapView.delegate as? PlacePickerMapView.Coordinator)
        let target = mapView.convert(CGPoint(x: 40, y: 40), toCoordinateFrom: mapView)
        coordinator.move(to: target, on: mapView)
        XCTAssertEqual(chosen.place, BaseCoordinate(target))
    }

    // MARK: Helpers

    @MainActor final class ChosenPlace { var place: BaseCoordinate? }

    private func makeWorkspace(files: [String: String]) async throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "MapPins", for: self).root
        for (name, text) in files { try Data(text.utf8).write(to: vault.appendingPathComponent(name)) }
        let index = try VaultIndex(databaseURL: try TemporaryVault.make(prefix: "MapPinsIndex", for: self).root.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        await workspace.refreshDirectory()
        return workspace
    }

    private func host(_ rootView: some View) throws -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: AnyView(rootView))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        windows.append(window)
        return controller
    }

    private func mapView(in controller: UIViewController) async throws -> MKMapView {
        var mapView: MKMapView?
        try await waitUntil("a map view laid out") {
            mapView = Self.firstMapView(in: controller.view)
            return (mapView?.bounds.width ?? 0) > 0
        }
        return try XCTUnwrap(mapView)
    }

    private static func firstMapView(in view: UIView) -> MKMapView? {
        if let mapView = view as? MKMapView { return mapView }
        return view.subviews.lazy.compactMap(firstMapView(in:)).first
    }

    private func attachScreenshot(of controller: UIViewController, named name: String) {
        guard let window = controller.view.window else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
