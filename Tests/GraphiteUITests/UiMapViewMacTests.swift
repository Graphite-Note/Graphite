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

/// The Map View core plugin in MapKit's map view: the vault's placed notes, a note's linked
/// places in the right sidebar, and a marker that opens its note.
@MainActor
final class UiMapViewMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    func testTheVaultMapPlacesEveryNoteWithAPlaceAndAMarkerOpensItsNote() async throws {
        let workspace = try await makeWorkspace()
        let mapView = try await show(VaultMapScreen(workspace: workspace))
        try await waitUntil { Self.notePaths(on: mapView) == ["Lausanne.md", "Paris.md", "Tokyo.md"] }

        let paris = try XCTUnwrap(mapView.annotations.first { annotation in (annotation as? PlacedNoteAnnotation)?.path.rawValue == "Paris.md" })
        mapView.selectAnnotation(paris, animated: false)
        try await waitUntil { workspace.selection?.rawValue == "Paris.md" }
    }

    /// MapKit's marker has no action of its own for VoiceOver on the Mac.
    func testVoiceOversPressOnAMarkerOpensItsNoteAndItsActionsAreTheMenus() async throws {
        let workspace = try await makeWorkspace()
        let mapView = try await show(VaultMapScreen(workspace: workspace))
        try await waitUntil { Self.notePaths(on: mapView).count == 3 }
        let paris = try XCTUnwrap(mapView.annotations.first { annotation in (annotation as? PlacedNoteAnnotation)?.path.rawValue == "Paris.md" })
        // MapKit makes no markers in a window that is not on screen: the map is asked for one, as MapKit asks it.
        let marker = try XCTUnwrap(mapView.delegate?.mapView?(mapView, viewFor: paris) as? PlacedNoteMarkerView)
        mapView.addSubview(marker)
        let path = try XCTUnwrap(marker.annotation as? PlacedNoteAnnotation).path
        XCTAssertEqual(marker.accessibilityRole(), .button)
        XCTAssertEqual(marker.accessibilityCustomActions()?.map(\.name), ["Icon…", "Move Pin…", "Copy Coordinates", "Open in Maps"])
        XCTAssertTrue(marker.accessibilityPerformPress())
        try await waitUntil("the marker's note opens") { workspace.selection == path }
    }

    func testTheLocalMapShowsTheOpenNoteAndTheNotesItLinksTo() async throws {
        let workspace = try await makeWorkspace()
        let store = try XCTUnwrap(workspace.store)
        let parisPath = try VaultPath("Paris.md")
        let session = try MarkdownSession(path: parisPath, snapshot: try await store.read(parisPath), store: store, didSave: { _ in })
        let mapView = try await show(LocalMapPanel(session: session, workspace: workspace))
        // Paris links to Lausanne; Tokyo is placed but not linked, and Notes.md has no place.
        try await waitUntil { Self.notePaths(on: mapView) == ["Lausanne.md", "Paris.md"] }
    }

    /// MapKit's own location control is on the Mac's maps too, and showing the map asks nothing of
    /// the device's location; without a location to ask (`deviceLocation` unset) there is no control.
    func testTheMapsOfferMapKitsLocationControlAndAskNothingUntilItIsUsed() async throws {
        let workspace = try await makeWorkspace()
        let location = AnsweringDeviceLocation(access: .notAsked, answer: .granted, position: nil)
        let mapView = try await show(VaultMapScreen(workspace: workspace).environment(\.deviceLocation, location))
        try await waitUntil { Self.notePaths(on: mapView).count == 3 }
        XCTAssertTrue(mapView.showsUserTrackingButton, "The map offers MapKit's location control.")
        XCTAssertFalse(mapView.showsUserLocation, "The person is not shown before the control is used.")
        XCTAssertFalse(location.wasAskedAnything, "Nothing is asked before the control is used.")

        let mapWithoutLocation = try await show(VaultMapScreen(workspace: workspace))
        try await waitUntil { Self.notePaths(on: mapWithoutLocation).count == 3 }
        XCTAssertFalse(mapWithoutLocation.showsUserTrackingButton)
    }

    /// On the Mac the map has a window of its own: a note opened from it shows in the window of notes, and the map stays.
    func testANoteOpenedFromTheMapsWindowShowsInTheWindowOfNotesAndTheMapStays() async throws {
        let workspace = try await makeWorkspace()
        var timesBroughtToFront = 0
        workspace.openWindow.bringToFront = { timesBroughtToFront += 1 }
        let mapView = try await show(VaultMapScreen(workspace: workspace, isInWindowOfItsOwn: true))
        try await waitUntil { Self.notePaths(on: mapView).count == 3 }
        let paris = try XCTUnwrap(mapView.annotations.first { annotation in (annotation as? PlacedNoteAnnotation)?.path.rawValue == "Paris.md" })
        mapView.selectAnnotation(paris, animated: false)
        try await waitUntil { workspace.selection?.rawValue == "Paris.md" }
        XCTAssertEqual(timesBroughtToFront, 1)
        XCTAssertTrue(try XCTUnwrap(mapView.window).isVisible, "The map is still there for the next note.")
    }

    func testTheMapsWindowStartsAnewForAnotherWindowOrANoteToCentreOnAndIsEmptyOnceClosed() async throws {
        let content = MacMapWindowContent()
        let first = VaultMapScreen(workspace: WorkspaceModel(), isInWindowOfItsOwn: true)
        let second = VaultMapScreen(workspace: WorkspaceModel(), isInWindowOfItsOwn: true)
        content.show(first)
        let shown = content.mapNumber
        content.show(first)
        XCTAssertEqual(content.mapNumber, shown, "Map View chosen again brings the map to the front as it was left.")
        first.workspace.showOnMap(try VaultPath("Paris.md"))
        content.show(first)
        XCTAssertEqual(content.mapNumber, shown + 1, "Show on Map centres the open map on the note.")
        XCTAssertEqual(content.map?.focusPathInItsWindow?.rawValue, "Paris.md")
        XCTAssertNil(first.workspace.mapFocusPath, "The note is asked for once.")
        content.show(first)
        XCTAssertEqual(content.mapNumber, shown + 1, "Map View chosen again leaves the map where it is.")
        XCTAssertEqual(content.map?.focusPathInItsWindow?.rawValue, "Paris.md")
        content.show(second)
        XCTAssertEqual(content.mapNumber, shown + 2)
        content.windowOfNotesClosed(showing: first)
        XCTAssertIdentical(content.map?.workspace, second.workspace, "Another window of notes closing leaves the map.")
        content.windowOfNotesClosed(showing: second)
        XCTAssertNil(content.map)
        content.show(first)
        content.windowClosed()
        XCTAssertNil(content.map)
        content.show(first)
        XCTAssertNil(content.map?.focusPathInItsWindow, "The next map shows every note again.")
    }

    // MARK: Helpers

    private static func notePaths(on mapView: MKMapView) -> [String] {
        mapView.annotations.compactMap { annotation in (annotation as? PlacedNoteAnnotation)?.path.rawValue }.sorted()
    }

    private func makeFolder(_ prefix: String) throws -> URL {
        let folder = try TemporaryVault.make(prefix: prefix, for: self).root
        return folder
    }

    private func makeWorkspace() async throws -> WorkspaceModel {
        let vault = try makeFolder("MapVault")
        let notes = [
            "Paris.md": "---\ncoordinates: [48.8566, 2.3522]\n---\n# Paris\nOn the way to [[Lausanne]].\n",
            "Lausanne.md": "---\ncoordinates: \"46.5197, 6.6323\"\n---\n# Lausanne\n",
            "Tokyo.md": "---\ncoordinates: [35.6762, 139.6503]\n---\n# Tokyo\n",
            "Notes.md": "# Notes\nSee [[Paris]].\n",
        ]
        for (name, text) in notes { try Data(text.utf8).write(to: vault.appendingPathComponent(name)) }
        let index = try VaultIndex(databaseURL: try makeFolder("MapIndex").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        await workspace.listings.listAgain()
        return workspace
    }

    private func show(_ view: some View) async throws -> MKMapView {
        // Closable: choosing a marker dismisses the map screen, which asks its window to close (`performClose`), and a
        // window without a close button answers with the Mac's alert sound (2026-11-19, heard during the Mac suites).
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        // Swift owns the window; closing it in tearDown must not release it a second time.
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        windows.append(window)
        var mapView: MKMapView?
        try await waitUntil {
            mapView = Self.firstMapView(in: window.contentView)
            return mapView != nil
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
#endif
