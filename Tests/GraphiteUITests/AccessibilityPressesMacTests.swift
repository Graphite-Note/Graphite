/**
 * File: AccessibilityPressesMacTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What VoiceOver on the Mac finds and presses where a click is a tap gesture: the palette's rows, a stacked
 *              tab's spine, a map's pins, the notes of a base, a canvas card, a cover's and a heading's buttons, a picture and the Emoji button.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// A tap gesture gives VoiceOver on the Mac nothing to press, so each of these views names what a press does. The tests press
/// the elements SwiftUI makes for the views (`HostedAccessibility`), as VoiceOver does.
@MainActor
final class AccessibilityPressesMacTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var openedPaths: [VaultPath] = []

    override func setUp() async throws {
        HostedAccessibility.turnOn(for: self)
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    private func show(_ content: some View, size: CGSize = CGSize(width: 900, height: 600)) -> NSView {
        let hostingView = NSHostingView(rootView: AnyView(content.frame(width: size.width, height: size.height)))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        // Beside every screen, where AppKit leaves a window without a title bar: under the pointer, a view shows what the
        // pointer brings out.
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.showInvisibly()
        windows.append(window)
        return hostingView
    }

    /// The first element that `isWanted` takes, once the view has made it.
    private func element(_ description: String, in view: NSView, file: StaticString = #filePath, line: UInt = #line,
                         where isWanted: (HostedAccessibilityElement) -> Bool) async throws -> HostedAccessibilityElement {
        var found: HostedAccessibilityElement?
        try await waitUntil(description, timeoutSeconds: 10, file: file, line: line) {
            found = HostedAccessibility.elements(in: view).first(where: isWanted)
            return found != nil
        }
        return try XCTUnwrap(found, description, file: file, line: line)
    }

    // MARK: The palette, stacked tabs and a map

    func testAPressOnARowOfThePaletteOpensWhatItNames() async throws {
        var opened: [String] = []
        let items = ["Lab report", "Signals exam"].map { title in
            PaletteItem(id: title, title: title, systemImage: "doc", run: { opened.append(title) })
        }
        let view = show(QuickPalette(prompt: "Search files", query: .constant(""), items: items, emptyMessage: "No file", close: {}))
        let row = try await element("the second row", in: view) { element in element.isButton && element.label.contains("Signals exam") }
        row.press()
        XCTAssertEqual(opened, ["Signals exam"])
    }

    func testAPressOnAStackedTabsSpineChoosesTheTabAndItsActionsCloseIt() async throws {
        var layout = TabLayout()
        let firstTab = layout.focusedGroup.activeTabID
        let secondTab = layout.addTab()
        var chosen: [UUID] = []
        var closed: [UUID] = []
        let actions = StackedTabActions(title: { tab in tab.id == firstTab ? "Lab report" : "Signals exam" }, choose: { tab in chosen.append(tab) },
                                        activate: { _ in }, close: { tab in closed.append(tab) }, closeOthers: { _ in }, togglePin: { _ in }, unstack: {})
        let view = show(StackedTabsView(group: layout.focusedGroup, isFocused: true, actions: actions) { _, _ in Color.clear })
        let spine = try await element("the first tab's spine", in: view) { element in element.isButton && element.label == "Lab report" }
        spine.press()
        XCTAssertEqual(chosen, [firstTab])

        let otherSpine = try await element("the second tab's spine", in: view) { element in element.isButton && element.label == "Signals exam" }
        XCTAssertTrue(otherSpine.perform(actionNamed: "Close"))
        XCTAssertEqual(closed, [secondTab])
    }

    func testAPressOnAMapsPinShowsTheCardOfItsNote() async throws {
        let definition = try BaseDefinition.parse("views:\n  - type: map\n    name: Map\n    order: [file.name]\n    coordinates: note.coordinates\n")
        let records = try [("Bakery.md", "[46.5200, 6.5668]"), ("Library.md", "[46.5318, 6.5868]")].map { name, coordinates in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: "coordinates: \(coordinates)")))
        }
        let result = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
        let view = show(BaseMapView(result: result, actions: openingActions, vaultPlaces: { [] }))
        let pin = try await element("the library's pin", in: view) { element in element.isButton && element.label.contains("Library") }
        let buttonsBefore = HostedAccessibility.elements(in: view).filter { element in element.label.contains("Library") }.count
        pin.press()
        try await waitUntil("the library's card", timeoutSeconds: 10) {
            HostedAccessibility.elements(in: view).filter { element in (element.label + element.value).contains("Library") }.count > buttonsBefore
        }
    }

    // MARK: A picture and the Emoji button

    private func picture(edit: (() -> Void)? = nil, view: (() -> Void)?) throws -> some View {
        let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return EmbeddedImageView(image: try XCTUnwrap(context.makeImage()), aspectRatio: 2, displayWidth: 200, edit: edit, view: view)
    }

    func testAPressOnAPictureOfANoteZoomsIntoItAndOneOnADrawingEditsIt() async throws {
        var opened: [String] = []
        let shownPicture = show(try picture(view: { opened.append("zoom") }))
        try await element("the picture", in: shownPicture) { element in element.isButton && element.hint == "Opens the image to zoom" }.press()
        let shownDrawing = show(try picture(edit: { opened.append("edit") }, view: { opened.append("zoom") }))
        try await element("the drawing", in: shownDrawing) { element in element.isButton && element.hint == "Opens the drawing to edit" }.press()
        XCTAssertEqual(opened, ["zoom", "edit"])
    }

    /// Asks for nothing on the network: the test refuses every address, and a playlist's card asks for no picture then.
    func testAPressOnAYouTubeCardOpensItsAddress() async throws {
        URLProtocol.registerClass(RefusedAddress.self)
        addTeardownBlock { URLProtocol.unregisterClass(RefusedAddress.self) }
        let address = try XCTUnwrap(URL(string: "https://www.youtube.com/playlist?list=PLmadeUpForThisTest"))
        var opened: [URL] = []
        let view = show(WebVideoCard(video: try XCTUnwrap(WebVideo(address: address)), writtenTitle: "Lab videos")
            .environment(\.openURL, OpenURLAction { location in opened.append(location); return .handled }))
        let card = try await element("the card", in: view) { element in element.label == "YouTube playlist: Lab videos" }
        card.press()
        XCTAssertEqual(opened, [address])
    }

    func testAPressOnTheEmojiButtonOpensTheCharacterViewer() async throws {
        let view = show(EmojiInputButton(currentEmoji: nil) { _ in })
        let button = try await element("the Emoji button", in: view) { element in element.isButton && element.label == "Emoji" }
        let field = try XCTUnwrap(Self.characterPaletteField(in: view))
        var openings = 0
        field.orderFrontViewer = { _ in openings += 1 }
        button.press()
        XCTAssertEqual(openings, 1)
        XCTAssertNotNil(field.currentEditor(), "The viewer types into the button's field.")
    }

    private static func characterPaletteField(in view: NSView) -> CharacterPaletteField? {
        (view as? CharacterPaletteField) ?? view.subviews.lazy.map(characterPaletteField(in:)).first { field in field != nil } ?? nil
    }

    // MARK: A canvas card

    /// While the board is written on, a card shown with its content is selected from its actions; read, it has none to select it.
    func testACanvasCardShownWithItsContentIsSelectedFromItsActions() async throws {
        let vault = try TemporaryVault.make(prefix: "AccessibilityPressesCanvas", for: self)
        let canvasPath = try VaultPath("Board.canvas")
        try vault.writeFile(canvasPath.rawValue,
                            text: "{\"nodes\":[{\"id\":\"1\",\"type\":\"text\",\"x\":0,\"y\":0,\"width\":300,\"height\":200,\"text\":\"Lab report\"}],\"edges\":[]}")
        let store = VaultStore(root: vault.root)
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: try IsolatedDeviceState.make(prefix: "AccessibilityPresses", for: self).preferences) { _ in }
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let environment = CanvasCardEnvironment(
            canvasPath: canvasPath, root: vault.root, index: try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite")),
            configuration: ReadingConfiguration(), renderCache: CanvasCardRenderCache(), follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in },
            baseContext: nil, imageActions: nil)
        let view = show(CanvasBoardView(session: session, environment: environment, alwaysShowsAccessibilityElements: true))
        _ = try await element("the card, read", in: view) { element in element.label == "Text card" }
        XCTAssertFalse(HostedAccessibility.elements(in: view).contains { element in element.actionNames.contains("Select Card") })

        session.isWriting = true
        let card = try await element("the card's action", in: view) { element in element.actionNames.contains("Select Card") }
        XCTAssertEqual(card.label, "Text card")
        XCTAssertTrue(card.perform(actionNamed: "Select Card"))
        XCTAssertEqual(session.selectedNodeIdentifiers, ["1"])
    }

    // MARK: Buttons a pointer brings out

    private func cover(removing remove: @escaping () -> Void = {}) -> some View {
        let actions = NoteAdditionActions(addEmoji: {}, addCover: { _ in }, removeCover: remove, addDetails: {})
        return NotePageCover(banner: NoteBanner(source: .vaultFile(linkTarget: "Cover.png"), verticalFocus: 0.5), actions: actions, height: 200)
    }

    func testACoversButtonsShowWithoutAPointerWhileVoiceOverIsOn() async throws {
        let withoutVoiceOver = show(cover())
        _ = try await element("the cover", in: withoutVoiceOver) { element in element.label == "Banner" }
        XCTAssertFalse(HostedAccessibility.elements(in: withoutVoiceOver).contains { element in element.label == "Reposition" })

        try HostedAccessibility.claimVoiceOverIsOn(for: self)
        let withVoiceOver = show(cover())
        _ = try await element("Reposition", in: withVoiceOver) { element in element.isButton && element.label == "Reposition" }
        _ = try await element("Change Banner", in: withVoiceOver) { element in element.label == "Change Banner" }
    }

    func testAnOpenHeadingsFoldButtonShowsWithoutAPointerWhileVoiceOverIsOn() async throws {
        let vault = try TemporaryVault.make(prefix: "AccessibilityPressesHeading", for: self)
        let build = try await ReadingViewBuilder().build(
            source: "# Homework\n\nTwo exercises.\n", note: try VaultPath("Homework.md"), root: vault.root,
            index: try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite")), configuration: ReadingConfiguration())
        var toggled: [String] = []
        func reading() -> some View {
            ScrollView {
                VStack(alignment: .leading) {
                    ReadingBlocksView(blocks: build.blocks, root: vault.root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in },
                                      openPDF: { _, _ in }, updateProperties: nil,
                                      folding: ReadingFolding(foldedKeys: [], toggle: { key in toggled.append(key) }))
                }.padding(40)
            }.environment(\.readingFoldKeys, build.foldKeys)
        }
        let withoutVoiceOver = show(reading())
        _ = try await element("the note", in: withoutVoiceOver) { element in (element.label + element.value).contains("Two exercises.") }
        XCTAssertFalse(HostedAccessibility.elements(in: withoutVoiceOver).contains { element in element.label.hasPrefix("Fold") })

        try HostedAccessibility.claimVoiceOverIsOn(for: self)
        let withVoiceOver = show(reading())
        let foldButton = try await element("the fold button", in: withVoiceOver) { element in element.isButton && element.label.hasPrefix("Fold") }
        foldButton.press()
        XCTAssertEqual(toggled, Array(build.foldKeys.headingKeysByBlock.values))
    }

    // MARK: The notes of a base

    /// A view of two notes, grouped by `status`, whose properties are listed in `order`.
    private func baseResult(viewType: String, order: String) throws -> BaseQueryResult {
        let definition = try BaseDefinition.parse("views:\n  - type: \(viewType)\n    name: Notes\n    groupBy:\n      property: status\n"
            + "      direction: ASC\n    order: [\(order)]\n")
        let records = try [("Lab report.md", "Open"), ("Signals exam.md", "Done")].map { name, status in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: "status: \(status)\ncourse: Signals")))
        }
        return BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
    }

    private var openingActions: BaseViewActions {
        BaseViewActions(openPath: { [weak self] path in self?.openedPaths.append(path) }, openLink: { _ in }, editRequest: { _, _, _ in nil },
                        beginEditing: { _ in }, toggleCheckbox: { _, _ in }, requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(),
                        vaultRoot: URL(filePath: "/Accessibility test vault"), contentVersion: 0) // No picture is read.
    }

    private func notesOfABase(viewType: String, order: String) throws -> AnyView {
        let result = try baseResult(viewType: viewType, order: order)
        return switch viewType {
        case "table": AnyView(BaseTableView(result: result, sortKeys: [], actions: openingActions, sort: { _, _ in }))
        case "list": AnyView(BaseListView(result: result, actions: openingActions))
        case "cards": AnyView(BaseCardsView(result: result, actions: openingActions))
        default: AnyView(BaseKanbanView(result: result, actions: openingActions, moves: BaseKanbanMoves(canMove: { _ in false }, move: { _, _ in })))
        }
    }

    func testTheNameOfANoteInABaseIsAButtonThatOpensIt() async throws {
        let labReport = try VaultPath("Lab report.md")
        for viewType in ["table", "list", "cards", "kanban"] {
            openedPaths = []
            let view = show(try notesOfABase(viewType: viewType, order: "file.name, note.course"))
            let name = try await element("the note's name in the \(viewType)", in: view) { element in
                element.isButton && element.label == "Lab report"
            }
            name.press()
            XCTAssertEqual(openedPaths, [labReport], "A press in the \(viewType)")
        }
    }

    /// A view that shows a property where the name would be still has a button for each note.
    func testANoteOpensFromABaseThatDoesNotShowItsName() async throws {
        let labReport = try VaultPath("Lab report.md")
        for viewType in ["table", "list", "kanban"] {
            openedPaths = []
            let view = show(try notesOfABase(viewType: viewType, order: "note.course"))
            let opening = try await element("the note's button in the \(viewType)", in: view) { element in element.label == "Open Lab report" }
            XCTAssertTrue(opening.isButton)
            opening.press()
            XCTAssertEqual(openedPaths, [labReport], "A press in the \(viewType)")
        }
    }

    func testEveryRowOfABaseHasOpenAmongItsActions() async throws {
        for viewType in ["table", "list", "cards", "kanban"] {
            openedPaths = []
            let view = show(try notesOfABase(viewType: viewType, order: "file.name, note.course"))
            let row = try await element("a row with Open in the \(viewType)", in: view) { element in element.actionNames.contains("Open") }
            XCTAssertTrue(row.perform(actionNamed: "Open"))
            XCTAssertEqual(openedPaths.count, 1, "Open in the \(viewType)")
        }
    }
}

/// Refuses every address, so that a card shown by a test reaches no server.
private final class RefusedAddress: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
#endif
