/**
 * File: UiMapNoteIconsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A note's icon on the maps (Docs/Map-view-todo.md section 2): what a marker draws for each way of
 *              writing an icon, the picker's symbols and search, an icon chosen on a base's map written into the note,
 *              and the vault's maps drawing a note's icon, offering Icon… and redrawing a changed icon in place.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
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
final class UiMapNoteIconsTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!
    private var windows: [NSWindow] = []

    private let paris = "---\ncoordinates: [48.8566, 2.3522]\nicon: LiLandmark\nkind: castle\n---\n# Paris\nOn the way to [[Lausanne]].\n"
    private let lausanne = "---\ncoordinates: \"46.5197, 6.6323\"\n---\n# Lausanne\n"

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "MapNoteIconsVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        try write(paris, to: "Paris.md")
        try write(lausanne, to: "Lausanne.md")
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    // MARK: What a marker draws

    func testAMarkersTextIsReadInEveryWayAnIconIsWrittenAndDrawnFilled() throws {
        XCTAssertEqual(MapMarkerGlyph(markerText: "star"), .symbol(systemName: "star.fill"), "The Maps plugin's Lucide name.")
        XCTAssertEqual(MapMarkerGlyph(markerText: "lucide-star"), .symbol(systemName: "star.fill"))
        XCTAssertEqual(MapMarkerGlyph(markerText: "LiStar"), .symbol(systemName: "star.fill"), "Iconize's name, as More › Icon… writes it.")
        XCTAssertEqual(MapMarkerGlyph(markerText: "car"), .symbol(systemName: "car.fill"))
        XCTAssertEqual(MapMarkerGlyph(markerText: "heart.fill"), .symbol(systemName: "heart.fill"), "An SF Symbol name, filled already.")
        XCTAssertEqual(MapMarkerGlyph(markerText: "gamepad-2"), .symbol(systemName: "gamecontroller.fill"), "A symbol of the new groups.")
        XCTAssertEqual(MapMarkerGlyph(markerText: "🍕"), .emoji("🍕"))
        XCTAssertEqual(MapMarkerGlyph(markerText: "castle"), .symbol(systemName: "building.columns.fill"),
                       "A name the map read before the pairings keeps its near symbol.")
        XCTAssertNil(MapMarkerGlyph(markerText: "no.such.symbol.anywhere"), "A symbol the system lacks draws the plain marker.")
        XCTAssertNil(MapMarkerGlyph(markerText: "LiTentTree"), "An Iconize name without a pairing draws nothing.")
        XCTAssertNil(MapMarkerGlyph(icon: .picture(.webAddress(try XCTUnwrap(URL(string: "https://example.com/icon.png"))))),
                     "A picture icon keeps the plain marker.")
        XCTAssertEqual(MapMarkerGlyph.icon(forMarkerText: "map-pin"), .symbol(systemName: "mappin"),
                       "The picker starts from the unfilled symbol it offers.")
    }

    func testEverySymbolOfThePickerExistsOnTheMac() {
        for pairing in NoteIconSymbols.pairings {
            XCTAssertNotNil(NSImage(systemSymbolName: pairing.systemName, accessibilityDescription: nil), pairing.systemName)
        }
    }

    func testTheSearchFindsIconsByTheirNameTheirSymbolOrTheirGroup() {
        let pinMatches = NoteIconPicker.pairings(matching: "pin").map(\.iconizeName)
        XCTAssertTrue(pinMatches.contains("LiMapPin"))
        XCTAssertTrue(pinMatches.contains("LiPin"))
        XCTAssertTrue(NoteIconPicker.pairings(matching: "gamecontroller").map(\.iconizeName).contains("LiGamepad2"), "The SF Symbol's name.")
        let foodGroup = NoteIconSymbols.categories.first { category in category.title == "Food and Drink" }
        XCTAssertEqual(NoteIconPicker.pairings(matching: "food"), foodGroup?.pairings, "A group's title finds its symbols.")
        XCTAssertTrue(NoteIconPicker.pairings(matching: "zzzz").isEmpty)
    }

    // MARK: Changing an icon on a base's map

    func testAMapWithoutAnIconPropertyDrawsEachNotesOwnIconAndWritesTheChosenOneIntoIt() async throws {
        let model = try await mapModel(markerIcon: nil)
        XCTAssertEqual(markerTexts(model), ["Paris": "LiLandmark", "Lausanne": nil], "Each note's own icon.")

        let lausannePath = try VaultPath("Lausanne.md")
        XCTAssertTrue(model.canSetMarkerIcon(of: lausannePath))
        let isSaved = await model.setMarkerIcon(.symbol(systemName: "mappin"), of: lausannePath)
        XCTAssertTrue(isSaved)
        XCTAssertNil(model.actionErrorMessage)
        XCTAssertEqual(try text(at: "Lausanne.md"), "---\ncoordinates: \"46.5197, 6.6323\"\nicon: LiMapPin\n---\n# Lausanne\n")
        XCTAssertEqual(markerTexts(model)["Lausanne"], "LiMapPin", "The marker shows it once the note is saved.")

        let isRemoved = await model.setMarkerIcon(nil, of: try VaultPath("Paris.md"))
        XCTAssertTrue(isRemoved)
        XCTAssertEqual(try text(at: "Paris.md"), paris.replacingOccurrences(of: "icon: LiLandmark\n", with: ""), "No icon removes the property only.")
    }

    func testAMapWhoseIconsAreANotePropertyWritesTheMapsPluginsLucideName() async throws {
        let model = try await mapModel(markerIcon: "note.kind")
        XCTAssertEqual(markerTexts(model), ["Paris": "castle", "Lausanne": nil])
        let isSaved = await model.setMarkerIcon(.symbol(systemName: "gamecontroller"), of: try VaultPath("Paris.md"))
        XCTAssertTrue(isSaved)
        XCTAssertEqual(try text(at: "Paris.md"), paris.replacingOccurrences(of: "kind: castle", with: "kind: gamepad-2"),
                       "The property the view names, in the name Obsidian's Maps plugin draws; `icon` is left as it is.")
        XCTAssertEqual(markerTexts(model)["Paris"], "gamepad-2")
    }

    func testAMapWhoseIconsComeFromAFormulaChangesNoNote() async throws {
        let model = try await mapModel(markerIcon: "formula.Kind icon")
        XCTAssertEqual(markerTexts(model)["Paris"], "castle")
        let parisPath = try VaultPath("Paris.md")
        XCTAssertFalse(model.canSetMarkerIcon(of: parisPath))
        let isSaved = await model.setMarkerIcon(.emoji("🗼"), of: parisPath)
        XCTAssertFalse(isSaved)
        XCTAssertEqual(try text(at: "Paris.md"), paris)
    }

    // MARK: Changing an icon on the vault's maps

    func testTheWorkspaceWritesTheIconOfAClosedNoteIntoItsFile() async throws {
        let workspace = try await makeWorkspace()
        await workspace.setIcon(.emoji("🗼"), ofNoteAt: try VaultPath("Paris.md"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(at: "Paris.md"), paris.replacingOccurrences(of: "icon: LiLandmark", with: "icon: 🗼"))
        await workspace.setIcon(nil, ofNoteAt: try VaultPath("Lausanne.md"))
        XCTAssertEqual(try text(at: "Lausanne.md"), lausanne, "Removing an icon a note does not have changes nothing.")
    }

    func testTheWorkspaceWritesTheIconOfAnOpenNoteThroughItsSession() async throws {
        let workspace = try await makeWorkspace()
        let lausannePath = try VaultPath("Lausanne.md")
        _ = await workspace.open(lausannePath)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: lausannePath))
        await workspace.setIcon(.symbol(systemName: "tent"), ofNoteAt: lausannePath)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(NoteIconEditing.icon(in: session.text), .symbol(systemName: "tent"), "The open note's text has the icon.")
        try await waitUntil("the note is saved") { (try? self.text(at: "Lausanne.md").contains("icon: LiTent")) == true }
    }

    func testTheSidebarMapDrawsTheNotesIconsAndAMarkersMenuOpensTheIconPicker() async throws {
        let workspace = try await makeWorkspace()
        let parisPath = try VaultPath("Paris.md")
        let session = try MarkdownSession(path: parisPath, snapshot: try await store.read(parisPath), store: store, didSave: { _ in })
        let (mapView, window) = try await show(LocalMapPanel(session: session, workspace: workspace))
        var parisView: PlacedNoteMarkerView?
        try await waitUntil("Paris's marker is drawn") {
            parisView = Self.markerView(of: "Paris.md", on: mapView)
            return parisView != nil
        }
        let marker = try XCTUnwrap(parisView)
        XCTAssertNotNil(marker.glyphImage, "Paris draws its landmark.")
        XCTAssertNil(marker.glyphText)

        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(marker.menu(for: event))
        XCTAssertEqual(menu.items.map(\.title), ["Open Note", "Icon…", "Move Pin…", "Copy Coordinates", "Open in Maps"])
        menu.performActionForItem(at: 1)
        try await waitUntil("the icon picker opens") { window.attachedSheet != nil }

        // Its Cancel button takes Escape, and closes it without choosing an icon.
        let sheet = try XCTUnwrap(window.attachedSheet)
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: sheet.windowNumber,
                                                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        try await waitUntil("Cancel takes Escape") { sheet.performKeyEquivalent(with: escape) }
        try await waitUntil("the icon picker closes") { window.attachedSheet == nil }
        XCTAssertEqual(NoteIconEditing.icon(in: session.text), .symbol(systemName: "building.columns"))
    }

    func testAnIconChangedWhileTheMapIsShownRedrawsItsMarkerInPlace() async throws {
        let workspace = try await makeWorkspace()
        let parisPath = try VaultPath("Paris.md")
        let session = try MarkdownSession(path: parisPath, snapshot: try await store.read(parisPath), store: store, didSave: { _ in })
        let (mapView, _) = try await show(LocalMapPanel(session: session, workspace: workspace))
        var parisAnnotation: PlacedNoteAnnotation?
        try await waitUntil("Paris is on the map") {
            parisAnnotation = mapView.annotations.lazy.compactMap { annotation in annotation as? PlacedNoteAnnotation }.first { note in note.path == parisPath }
            return parisAnnotation != nil && Self.markerView(of: "Paris.md", on: mapView) != nil
        }

        await workspace.setIcon(.emoji("🗼"), ofNoteAt: parisPath)
        try await waitUntil("Paris's marker shows the new icon") { Self.markerView(of: "Paris.md", on: mapView)?.glyphText == "🗼" }
        XCTAssertNil(Self.markerView(of: "Paris.md", on: mapView)?.glyphImage)
        XCTAssertTrue(mapView.annotations.contains { annotation in annotation === parisAnnotation },
                      "The marker changed in place: the notes were not placed again, so the map was not framed again.")
    }

    // MARK: Helpers

    private func write(_ text: String, to relativePath: String) throws {
        try Data(text.utf8).write(to: vault.appendingPathComponent(relativePath))
    }

    private func text(at relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// A base with one map view of the two notes, whose icons come from `markerIcon`, or from each note's own `icon`.
    private func mapModel(markerIcon: String?) async throws -> BaseDocumentModel {
        let iconLine = markerIcon.map { property in "    markerIcon: \(property)\n" } ?? ""
        try write("filters: file.hasProperty(\"coordinates\")\nformulas:\n  Kind icon: kind\nviews:\n  - type: map\n    name: Map\n"
                  + "    order: [file.name]\n    coordinates: note.coordinates\n" + iconLine, to: "Places.base")
        _ = try await index.reconcile(root: vault)
        let basePath = try VaultPath("Places.base")
        let model = BaseDocumentModel(source: .file(basePath), contextPath: basePath, store: store, index: index)
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        XCTAssertEqual(model.selectedView?.type, .map)
        return model
    }

    private func markerTexts(_ model: BaseDocumentModel) -> [String: String?] {
        var texts: [String: String?] = [:]
        for row in model.result?.groups.flatMap(\.rows) ?? [] { texts[row.path.stem] = row.presentation.markerIcon }
        return texts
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

    private static func markerView(of path: String, on mapView: MKMapView) -> PlacedNoteMarkerView? {
        guard let note = mapView.annotations.first(where: { annotation in (annotation as? PlacedNoteAnnotation)?.path.rawValue == path }) else { return nil }
        return mapView.view(for: note) as? PlacedNoteMarkerView
    }

    private func show(_ view: some View) async throws -> (MKMapView, NSWindow) {
        // Closable, as the map tests' windows are: a window without a close button answers a close with the alert sound.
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
