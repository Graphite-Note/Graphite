/**
 * File: UiMapPinsTests.swift
 * --------------------------
 * Layer: Tests
 * Description: Map pins on the Mac (Docs/Map-pins-todo.md sections 1 to 3): a place written into a closed and an open
 *              note, a note made at a place, a marker's menu, the map's right-click New Note Here dropping the
 *              new-note pin, the picker's pin setting the place chosen and moving to a place found by search, the
 *              new-note pin moving to a place found in its card with the map showing it once, Show on Map centring on a
 *              note, a marker dragged to another place with Undo, and a moved place moving its marker without building
 *              every marker again.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 31/12/2026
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

/// The names of the places a lookup handed on.
@MainActor
private final class FoundPlaceNames {
    var names: [String] = []
}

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

    /// Cancel pressed while the suggestion chosen was still looked up brought the new-note pin back (HUNT-639).
    func testAPlaceLookedUpAfterCancelOrAnotherChoiceMovesNoPin() async {
        let lookup = LatestPlaceLookup()
        let place = tower
        let found = FoundPlaceNames()
        /// Starts a lookup that is answered when the continuation returned is finished.
        func choose(_ name: String) -> (answer: AsyncStream<Void>.Continuation, lookup: Task<Void, Never>) {
            let (answers, answer) = AsyncStream<Void>.makeStream()
            let started = lookup.start({
                for await _ in answers {}
                return FoundPlace(name: name, place: place)
            }, found: { result in found.names.append(result.name) })
            return (answer, started)
        }

        let first = choose("Eiffel Tower")
        let second = choose("Eiffel Tower Restaurant")
        second.answer.finish()
        await second.lookup.value
        first.answer.finish()
        await first.lookup.value
        XCTAssertEqual(found.names, ["Eiffel Tower Restaurant"], "The place chosen last stays, whichever is found last.")

        let third = choose("Champ de Mars")
        lookup.cancel()
        third.answer.finish()
        await third.lookup.value
        XCTAssertEqual(found.names, ["Eiffel Tower Restaurant"], "The card is gone: its pin does not come back.")
    }

    /// Create or Done pressed while the place chosen was still looked up took the pin's old place (HUNT-660).
    func testCreateWaitsForThePlaceBeingLookedUp() async {
        let lookup = LatestPlaceLookup(), found = FoundPlaceNames(), place = tower
        let isReadyAtOnce = await lookup.waitForAnswer()
        XCTAssertTrue(isReadyAtOnce, "Nothing is looked up.")

        let (answers, answer) = AsyncStream<Void>.makeStream()
        lookup.start({
            for await _ in answers {}
            return FoundPlace(name: "Eiffel Tower", place: place)
        }, found: { result in found.names.append(result.name) })
        let create = Task { await lookup.waitForAnswer() ? found.names : ["not found"] }
        answer.finish()
        let namesAtCreate = await create.value
        XCTAssertEqual(namesAtCreate, ["Eiffel Tower"], "The pin has moved before the note is made.")

        lookup.start({ nil }, found: { _ in XCTFail("No place was found.") })
        let isFound = await lookup.waitForAnswer()
        XCTAssertFalse(isFound, "No note is made at the old place without a word.")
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

    func testANoteMadeAtAPlaceWritesItAsTextWhereTheVaultTypesThePropertyAsText() async throws {
        let workspace = try await makeWorkspace()
        let settingsFolder = vault.appendingPathComponent(".obsidian", isDirectory: true)
        try FileManager.default.createDirectory(at: settingsFolder, withIntermediateDirectories: true)
        try Data(#"{"types": {"Coordinates": "text"}}"#.utf8).write(to: settingsFolder.appendingPathComponent("types.json"))

        let failure = await workspace.createNote(named: "Viewpoint", placedAt: tower)

        XCTAssertNil(failure)
        XCTAssertEqual(try text(at: "Viewpoint.md"), "---\ncoordinates: 48.85837, 2.294481\n---\n")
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
        XCTAssertEqual(markerMenu.items.map(\.title), ["Open Note", "Icon…", "Move Pin…", "Copy Coordinates", "Open in Maps"])
        markerMenu.performActionForItem(at: 2)
        try await waitUntil("Pick on Map opens") { window.attachedSheet != nil || window.childWindows?.isEmpty == false }

        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        let emptyPoint = CGPoint(x: 20, y: 20)
        let mapMenu = try XCTUnwrap(coordinator.newNotePinController.newNoteMenu(at: emptyPoint, on: mapView))
        XCTAssertEqual(mapMenu.items.map(\.title), ["New Note Here"])
        mapMenu.performActionForItem(at: 0)
        try await waitUntil("the new-note pin is on the map") { mapView.annotations.contains { annotation in annotation is NewNotePinAnnotation } }
        let pin = try XCTUnwrap(mapView.annotations.first { annotation in annotation is NewNotePinAnnotation })
        let expected = mapView.convert(emptyPoint, toCoordinateFrom: mapView)
        XCTAssertEqual(pin.coordinate.latitude, expected.latitude, accuracy: 0.000_01)
        XCTAssertEqual(pin.coordinate.longitude, expected.longitude, accuracy: 0.000_01)
    }

    func testDraggingAMarkerMovesTheNotesPlaceWithoutOpeningItAndUndoPutsItBack() async throws {
        let workspace = try await makeWorkspace()
        let lausanne = try VaultPath("Lausanne.md")
        let opened = OpenedPaths()
        let undo = FileUndoModel()
        let notes = [PlacedNote(path: lausanne, coordinate: try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323)))]
        let (mapView, _) = try await show(NotesMapView(
            notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { path in opened.paths.append(path) },
            fitRequest: 0, locationControl: MapUserLocationControl(), deviceLocation: nil, focusPath: lausanne,
            dragPin: { path, previousPlace, place in
                await workspace.movePlace(ofNoteAt: path, from: previousPlace, to: place, undo: undo)
            }))
        var marker: PlacedNoteMarkerView?
        try await waitUntil("Lausanne's marker is drawn") {
            marker = mapView.annotations.first { annotation in annotation is PlacedNoteAnnotation }.flatMap { note in mapView.view(for: note) } as? PlacedNoteMarkerView
            return marker != nil
        }
        let markerView = try XCTUnwrap(marker)
        XCTAssertTrue(markerView.isDraggable)
        // MapKit's own drag, as its delegate hears it: a posted mouse drag never reaches MapKit in a package test.
        let coordinator = try XCTUnwrap(mapView.delegate as? NotesMapView.Coordinator)
        let note = try XCTUnwrap(markerView.annotation as? PlacedNoteAnnotation)
        coordinator.mapView(mapView, annotationView: markerView, didChange: .starting, fromOldState: .none)
        note.coordinate = CLLocationCoordinate2D(latitude: 46.2044, longitude: 6.1432)
        coordinator.mapView(mapView, annotationView: markerView, didChange: .ending, fromOldState: .dragging)
        // The Undo offer comes once the save returns, a moment after the file changes.
        try await waitUntil("Lausanne's place is written and its undo offered") { try self.text(at: "Lausanne.md") != self.lausanne && undo.offer != nil }
        XCTAssertEqual(opened.paths, [], "A drag moves the marker; it does not open the note.")
        let movedText = try text(at: "Lausanne.md")
        XCTAssertTrue(movedText.contains("46.2044"), movedText)
        XCTAssertNotNil(undo.offer)
        XCTAssertEqual(undo.offer?.message, "Moved the pin of “Lausanne”")
        await workspace.undoLastAction(of: undo)
        let restoredText = try text(at: "Lausanne.md")
        XCTAssertTrue(restoredText.contains("coordinates: 46.5197, 6.6323") && !restoredText.contains("46.2044"), "Undo writes the place back: \(restoredText)")
        XCTAssertNil(undo.offer)
    }

    /// HUNT-635: the marker stayed where it was let go although the note still had its old place.
    func testAMarkerGoesBackWhenItsNewPlaceCannotBeWritten() async throws {
        let notes = [PlacedNote(path: try VaultPath("Lausanne.md"), coordinate: try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323)))]
        let coordinator = NotesMapView(
            notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { _ in }, fitRequest: 0,
            locationControl: MapUserLocationControl(), deviceLocation: nil, dragPin: { _, _, _ in false }).makeCoordinator()
        let marker = PlacedNoteAnnotation(note: notes[0], title: "Lausanne")
        let previousCoordinate = marker.coordinate
        marker.coordinate = CLLocationCoordinate2D(latitude: 46.2044, longitude: 6.1432)

        coordinator.markerWasMoved(marker, from: previousCoordinate)

        try await waitUntil("the marker is back at the note's place") { marker.coordinate.latitude == previousCoordinate.latitude }
    }

    func testTheSameNotesWithAPlaceMovedMoveTheirMarkerAndKeepTheCamera() async throws {
        let lausanne = try VaultPath("Lausanne.md")
        let cairo = try VaultPath("Cairo.md")
        let shown = ShownNotes()
        shown.notes = [PlacedNote(path: lausanne, coordinate: try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323))),
                       PlacedNote(path: cairo, coordinate: try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357)))]
        let (mapView, _) = try await show(ShownNotesHost(shown: shown))
        var lausanneMarker: PlacedNoteAnnotation?
        try await waitUntil("Lausanne's marker is on the map") {
            lausanneMarker = mapView.annotations.lazy.compactMap { annotation in annotation as? PlacedNoteAnnotation }.first { note in note.path == lausanne }
            return lausanneMarker != nil
        }
        let regionBefore = mapView.region
        shown.notes[0] = PlacedNote(path: lausanne, coordinate: try XCTUnwrap(BaseCoordinate(latitude: 46.2044, longitude: 6.1432)))
        try await waitUntil("Lausanne's marker stands at its new place") { abs((lausanneMarker?.coordinate.latitude ?? 0) - 46.2044) < 0.0001 }
        XCTAssertTrue(mapView.annotations.contains { annotation in annotation === lausanneMarker }, "The marker itself moved; the markers were not built again.")
        XCTAssertEqual(mapView.region.center.latitude, regionBefore.center.latitude, accuracy: 0.0001, "The camera stays where it was.")
        shown.notes.append(PlacedNote(path: try VaultPath("Lima.md"), coordinate: try XCTUnwrap(BaseCoordinate(latitude: -12.0464, longitude: -77.0428))))
        try await waitUntil("a third note is on the map") { mapView.annotations.filter { annotation in annotation is PlacedNoteAnnotation }.count == 3 }
        XCTAssertTrue(mapView.annotations.contains { annotation in annotation === lausanneMarker }, "The markers of the other notes stay.")
    }

    /// A letter in the map's filter built every marker again, 0.7 seconds with 5,000 places on an iPad.
    func testAFilterTakesOffAndAddsOnlyTheMarkersOfTheNotesItChanges() async throws {
        func note(_ name: String, _ latitude: Double, icon: NoteIcon? = nil) throws -> PlacedNote {
            PlacedNote(path: try VaultPath("\(name).md"), coordinate: try XCTUnwrap(BaseCoordinate(latitude: latitude, longitude: 7)), icon: icon)
        }
        let shown = ShownNotes()
        shown.notes = [try note("Bern", 46.9), try note("Lausanne", 46.5), try note("Zurich", 47.4)]
        let (mapView, _) = try await show(ShownNotesHost(shown: shown))
        func markers() -> [String: PlacedNoteAnnotation] {
            Dictionary(mapView.annotations.compactMap { annotation in annotation as? PlacedNoteAnnotation }.map { marker in (marker.path.stem, marker) },
                       uniquingKeysWith: { first, _ in first })
        }
        try await waitUntil("the notes are on the map") { markers().count == 3 }
        let before = markers()

        shown.notes = [try note("Lausanne", 46.5, icon: .emoji("⛵️")), try note("Zurich", 47.2)]
        try await waitUntil("Bern is off the map") { markers()["Bern"] == nil }
        XCTAssertIdentical(markers()["Lausanne"], before["Lausanne"], "A note in both lists keeps its marker.")
        XCTAssertEqual(markers()["Lausanne"]?.icon, .emoji("⛵️"))
        XCTAssertEqual(markers()["Zurich"]?.coordinate.latitude, 47.2, "A note that moved meanwhile stands at its new place.")

        shown.notes = [try note("Bern", 46.9), try note("Lausanne", 46.5), try note("Zurich", 47.2)]
        try await waitUntil("Bern is back") { markers()["Bern"] != nil }
        XCTAssertIdentical(markers()["Lausanne"], before["Lausanne"])
        XCTAssertEqual(mapView.annotations.filter { annotation in annotation is PlacedNoteAnnotation }.count, 3)
        XCTAssertNil(markers()["Lausanne"]?.icon)
    }

    func testDraggingOneMarkerOfANoteWithSeveralPlacesMovesThatPlaceAndUndoPutsItBack() async throws {
        let workspace = try await makeWorkspace()
        let trip = try VaultPath("Lausanne.md")
        let geneva = try XCTUnwrap(BaseCoordinate(latitude: 46.2044, longitude: 6.1432))
        let cairo = try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357))
        try Data("---\ncoordinates: [46.5197, 6.6323, 46.2044, 6.1432]\n---\nTrip\n".utf8).write(to: vault.appendingPathComponent("Lausanne.md"))
        let undo = FileUndoModel()

        let isMoved = await workspace.movePlace(ofNoteAt: trip, from: geneva, to: cairo, undo: undo)
        XCTAssertTrue(isMoved)
        let movedText = try text(at: "Lausanne.md")
        XCTAssertTrue(movedText.contains("46.5197") && movedText.contains("30.0444") && !movedText.contains("46.2044"), movedText)

        await workspace.undoLastAction(of: undo)
        let restoredText = try text(at: "Lausanne.md")
        XCTAssertTrue(restoredText.contains("46.5197") && restoredText.contains("46.2044") && !restoredText.contains("30.0444"), restoredText)
    }

    func testANoteWithSeveralPlacesHasAMarkerForEachWhichMovesAlone() async throws {
        let trip = try VaultPath("Trip.md")
        let places = [(46.5197, 6.6323), (30.0444, 31.2357)]
        let shown = ShownNotes()
        shown.notes = try places.enumerated().map { placeIndex, place in
            PlacedNote(path: trip, coordinate: try XCTUnwrap(BaseCoordinate(latitude: place.0, longitude: place.1)), placeIndex: placeIndex)
        }
        let (mapView, _) = try await show(ShownNotesHost(shown: shown))
        func latitudes() -> [Double] {
            mapView.annotations.compactMap { annotation in (annotation as? PlacedNoteAnnotation)?.coordinate.latitude }.sorted()
        }
        try await waitUntil("both places have a marker") { latitudes() == [30.0444, 46.5197] }
        shown.notes[1] = PlacedNote(path: trip, coordinate: try XCTUnwrap(BaseCoordinate(latitude: -12.0464, longitude: -77.0428)), placeIndex: 1)
        try await waitUntil("only the second marker moved") { latitudes() == [-12.0464, 46.5197] }
    }

    func testShowOnMapOpensTheMapCentredOnTheNoteAndShowAllFramesEveryNote() async throws {
        let workspace = try await makeWorkspace()
        let lausanne = try VaultPath("Lausanne.md")
        workspace.showOnMap(lausanne)
        XCTAssertTrue(workspace.isMapPresented)
        XCTAssertEqual(workspace.mapFocusPath, lausanne)
        let notes = [PlacedNote(path: lausanne, coordinate: try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323))),
                     PlacedNote(path: try VaultPath("Cairo.md"), coordinate: try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357)))]
        let fitRequest = FitRequest()
        let (mapView, _) = try await show(FocusedMapHost(notes: notes, focusPath: lausanne, fitRequest: fitRequest))
        try await waitUntil("the map is centred on Lausanne") {
            abs(mapView.region.center.latitude - 46.5197) < 0.01 && mapView.region.span.latitudeDelta < 1
        }
        fitRequest.value += 1
        try await waitUntil("Show All frames Cairo too") { mapView.region.span.latitudeDelta > 10 }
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

    func testAPlaceFoundBySearchMovesThePickersPinAndShowsIt() async throws {
        let chosen = ChosenPlace()
        let focus = SearchFocus()
        let (mapView, _) = try await show(PickerHost(chosen: chosen, startingPlace: tower, focus: focus))
        try await waitUntil("the pin is at the starting place") { mapView.annotations.contains { annotation in annotation is MKPointAnnotation } }
        let cairo = try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357))
        focus.value = PlaceSearchFocus(request: 1, place: cairo)
        try await waitUntil("the map shows Cairo") {
            abs(mapView.region.center.latitude - cairo.latitude) < 0.01 && abs(mapView.region.center.longitude - cairo.longitude) < 0.01
        }
        let pins = mapView.annotations.filter { annotation in annotation is MKPointAnnotation }
        XCTAssertEqual(pins.count, 1, "One pin, moved.")
        XCTAssertEqual(pins.first.flatMap { pin in BaseCoordinate(pin.coordinate) }, cairo)
        XCTAssertNil(chosen.place, "The picker sets its own place with the focus; the map does not write it again.")
    }

    func testAPlaceFoundInTheNewNoteCardMovesThePinAndShowsItOnce() async throws {
        let pin = NewNotePinState()
        pin.place = tower
        let (mapView, _) = try await show(NewNotePinHost(pin: pin))
        try await waitUntil("the new-note pin is at the tower") {
            mapView.annotations.contains { annotation in annotation is NewNotePinAnnotation && BaseCoordinate(annotation.coordinate) == self.tower }
        }
        let cairo = try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357))
        pin.place = cairo
        pin.focus = .showing(cairo, after: pin.focus)
        XCTAssertEqual(pin.focus?.request, 1)
        try await waitUntil("the map shows Cairo around the pin") {
            abs(mapView.region.center.latitude - cairo.latitude) < 0.01 && abs(mapView.region.center.longitude - cairo.longitude) < 0.01
        }
        let pins = mapView.annotations.filter { annotation in annotation is NewNotePinAnnotation }
        XCTAssertEqual(pins.count, 1, "One pin, moved.")
        XCTAssertEqual(pins.first.flatMap { shownPin in BaseCoordinate(shownPin.coordinate) }, cairo)
        XCTAssertLessThan(mapView.region.span.latitudeDelta, 0.1, "A place found shows a few streets around it.")

        mapView.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: tower.latitude, longitude: tower.longitude),
                                             latitudinalMeters: 5_000, longitudinalMeters: 5_000), animated: false)
        let nearCairo = try XCTUnwrap(BaseCoordinate(latitude: 30.05, longitude: 31.24))
        pin.place = nearCairo
        try await waitUntil("the dragged pin moves") {
            mapView.annotations.contains { annotation in annotation is NewNotePinAnnotation && BaseCoordinate(annotation.coordinate) == nearCairo }
        }
        XCTAssertEqual(mapView.region.center.latitude, tower.latitude, accuracy: 0.01, "The place found is shown once; the camera stays after.")
    }

    /// The new note kept the name of the first place chosen when a second one was (HUNT-498).
    func testTheNewNotesNameFollowsThePlaceChosenLastUnlessItWasTyped() {
        XCTAssertEqual(NewNoteAtPlaceCard.name(typed: " ", filledIn: nil, choosing: "Belém"), "Belém")
        XCTAssertEqual(NewNoteAtPlaceCard.name(typed: "Belém", filledIn: "Belém", choosing: "Alfama"), "Alfama")
        XCTAssertEqual(NewNoteAtPlaceCard.name(typed: "Dinner", filledIn: "Belém", choosing: "Alfama"), "Dinner")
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
    @Observable final class FitRequest { var value = 0 }
    @Observable final class ShownNotes { var notes: [PlacedNote] = [] }
    final class OpenedPaths { var paths: [VaultPath] = [] }
    @Observable final class SearchFocus { var value: PlaceSearchFocus? }
    @Observable final class NewNotePinState {
        var place: BaseCoordinate?
        var focus: PlaceSearchFocus?
    }

    /// A map whose new-note pin and found place the test sets.
    private struct NewNotePinHost: View {
        let pin: NewNotePinState
        var body: some View {
            NotesMapView(notes: [], title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { _ in },
                         fitRequest: 0, locationControl: MapUserLocationControl(), deviceLocation: nil,
                         newNotePin: NotesMapNewNotePin(place: pin.place, centerRequest: 0, focus: pin.focus) { place in pin.place = place })
        }
    }

    private struct FocusedMapHost: View {
        let notes: [PlacedNote]
        let focusPath: VaultPath
        let fitRequest: FitRequest
        var body: some View {
            NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { _ in },
                         fitRequest: fitRequest.value, locationControl: MapUserLocationControl(), deviceLocation: nil, focusPath: focusPath)
        }
    }
    private struct ShownNotesHost: View {
        let shown: ShownNotes
        var body: some View {
            NotesMapView(notes: shown.notes, title: { path in path.stem }, highlightedPath: nil, accent: .blue, open: { _ in },
                         fitRequest: 0, locationControl: MapUserLocationControl(), deviceLocation: nil)
        }
    }
    /// The vault's placed notes, which the picker reads after it opens.
    @Observable final class FramedPlaces { var places: [BaseCoordinate] = [] }

    private struct PickerHost: View {
        let chosen: ChosenPlace
        let startingPlace: BaseCoordinate?
        var framed = FramedPlaces()
        var focus = SearchFocus()
        var body: some View {
            PlacePickerMapView(place: Binding(get: { chosen.place }, set: { place in chosen.place = place }), startingPlace: startingPlace,
                               framedPlaces: framed.places, accent: .blue, focus: focus.value)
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
        await workspace.listings.listAgain()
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
