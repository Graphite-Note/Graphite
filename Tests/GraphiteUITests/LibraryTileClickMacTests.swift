/**
 * File: LibraryTileClickMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A library tile on the Mac answers the mouse as the Finder's icons do: a click highlights it without opening
 *              it, a double-click opens it, and VoiceOver's press opens it too. ⌘A and Escape are the grid's while it has
 *              the keyboard, and a text field's while one is typed in. The menu of one of several chosen
 *              tiles is for all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class LibraryTileClickMacTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
        testBed.tearDown()
    }

    /// One tile in a window, counting what it asks for.
    private final class Asked {
        var opens = 0
        var choices: [LibrarySelection.Gesture] = []
    }

    private func showTile(_ asked: Asked) async throws -> NSHostingView<AnyView> {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text."])
        let entry = VaultEntry(path: try VaultPath("Lecture.md"), isDirectory: false, size: 5, modified: .now)
        let entries = LibraryEntryPresentation(displayName: { path in path.stem }, isBookmarked: { _ in false },
                                               menu: { entry in VaultEntryMenu(entry: entry, workspace: workspace, requestCreation: { _, _ in }) },
                                               accessibilityActions: { _ in [] }, fileLocation: { _ in nil })
        let tile = LibraryTile(entry: entry, library: LibraryModel(), entries: entries, sortOrder: .alphabetical, selection: .notSelecting,
                               open: { asked.opens += 1 }, choose: { gesture in asked.choices.append(gesture) },
                               dropActions: LibraryDropActions(receive: { _, _ in false }), findPictures: { _ in [] })
        let size = CGSize(width: 200, height: 260)
        let hosting = NSHostingView(rootView: AnyView(tile.frame(width: size.width, height: size.height)))
        let window = SilentKeyWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    /// A click at the middle of the view, sent through its window as AppKit delivers one; `clickCount` 2 is a double-click's
    /// second click.
    private func click(_ view: NSView, clickCount: Int) throws {
        let window = try XCTUnwrap(view.window)
        let location = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
            window.sendEvent(event)
        }
    }

    func testAClickHighlightsTheTileAndADoubleClickOpensIt() async throws {
        let asked = Asked()
        let hosting = try await showTile(asked)
        try click(hosting, clickCount: 1)
        try await waitUntil("the click reaches the tile") { !asked.choices.isEmpty }
        XCTAssertEqual(asked.choices, [.replace], "A click highlights the tile alone, as in the Finder.")
        XCTAssertEqual(asked.opens, 0, "A click does not open the file.")

        try click(hosting, clickCount: 2)
        try await waitUntil("the double-click opens the file") { asked.opens == 1 }
        XCTAssertEqual(asked.opens, 1)
    }

    /// A tile has no double-click for VoiceOver, so its press opens the file.
    func testVoiceOversPressOpensTheTilesFile() async throws {
        HostedAccessibility.turnOn(for: self)
        let asked = Asked()
        let hosting = try await showTile(asked)
        var tile: HostedAccessibilityElement?
        try await waitUntil("VoiceOver finds the tile") {
            tile = HostedAccessibility.elements(in: hosting).first { element in element.isButton && element.label.contains("Lecture") }
            return tile != nil
        }
        try XCTUnwrap(tile).press()
        XCTAssertEqual(asked.opens, 1)
        XCTAssertEqual(asked.choices, [])
    }

    /// The grid's keyboard and the choosing row beside a text field, as the library sits beside the sidebar's search.
    fileprivate struct ChoosingBesideAField: View {
        @MainActor @Observable final class Choice {
            var selection = LibrarySelection()
            var typedText = "Lecture"
        }

        @Bindable var choice: Choice
        let inputs: LibraryGridKeyboardInputs

        var body: some View {
            VStack {
                TextField("Search", text: $choice.typedText)
                if choice.selection.isSelecting {
                    LibrarySelectionHeader(content: LibrarySelectionBarContent(chosenCount: choice.selection.chosenCount, hasChosenAll: false,
                                                                               canShare: false),
                                           actions: LibrarySelectionBarActions(
                                               toggleSelectAll: { choice.selection.selectAll(of: inputs.library.items.map(\.path)) },
                                               share: {}, duplicate: {}, move: {}, delete: {}, done: { choice.selection.end() }),
                                           usesMenu: false)
                }
                Color.clear.modifier(LibraryGridKeyboard(selection: $choice.selection, inputs: inputs))
            }
        }
    }

    private func showChoosing(_ choice: ChoosingBesideAField.Choice) async throws -> NSWindow {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text.", "Summary.md": "Text."])
        let library = LibraryModel()
        let loader = LibraryPreviewLoader(root: vault) { _, _ in nil }
        await library.reload(source: LibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: vault),
                                                         finderAttributes: FinderFolderAttributes(root: vault)) { path, longerSidePixels in
            await loader.preview(of: path, longerSidePixels: longerSidePixels)
        }, sortOrder: .alphabetical)
        let entries = LibraryEntryPresentation(displayName: { path in path.stem }, isBookmarked: { _ in false },
                                               menu: { entry in VaultEntryMenu(entry: entry, workspace: workspace, requestCreation: { _, _ in }) },
                                               accessibilityActions: { _ in [] }, fileLocation: { _ in nil })
        let inputs = LibraryGridKeyboardInputs(library: library, entries: entries,
                                               actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                                               naming: LibraryTileNaming(), tileWidth: 120, gridPadding: 10, columnSpacing: 10, clickCount: 0, open: { _ in })
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ChoosingBesideAField(choice: choice, inputs: inputs))
        window.showInvisibly()
        windows.append(window)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.map { subview in self.textField(in: subview) }.first { found in found != nil } ?? nil
    }

    /// A key as the application hands it on: to the window's key equivalents first, then as a key press.
    private func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: characters,
                                                   charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    /// Whether the grid has the window's keyboard: SwiftUI gives it to a view of its own inside the hosting view.
    private func hasGridKeyboard(_ window: NSWindow) -> Bool {
        guard let responder = window.firstResponder as? NSView, let content = window.contentView else { return false }
        return !(responder is NSText) && !(responder is NSTextField) && responder.isDescendant(of: content)
    }

    /// Select All as the Edit menu sends it: to the first responder in the chain that answers it.
    private func selectAllFromTheEditMenu(in window: NSWindow) throws {
        let action = #selector(NSResponder.selectAll(_:))
        var responder = window.firstResponder
        while let current = responder, !current.responds(to: action) { responder = current.nextResponder }
        try XCTUnwrap(responder, "Nothing answers Select All.").perform(action, with: nil)
    }

    /// ⌘A and Escape in a field, as the sidebar's search or a palette, chose every tile and ended the choosing.
    func testAFieldKeepsSelectAllAndEscapeWhileTilesAreChosen() async throws {
        let choice = ChoosingBesideAField.Choice()
        choice.selection.begin()
        choice.selection.apply(.toggle, to: try VaultPath("Lecture.md"), among: [])
        let window = try await showChoosing(choice)
        let field = try XCTUnwrap(textField(in: XCTUnwrap(window.contentView)))
        try await waitUntil("the grid takes the keyboard") { hasGridKeyboard(window) }
        XCTAssertTrue(window.makeFirstResponder(field))
        try press("a", keyCode: 0, modifiers: .command, in: window)
        XCTAssertEqual(choice.selection.chosenCount, 1, "⌘A is the field's.")
        try press("\u{1B}", keyCode: 53, in: window)
        XCTAssertTrue(choice.selection.isSelecting, "Escape is the field's.")
    }

    /// Edit › Select All did nothing in the library until Select had been chosen from a menu.
    func testSelectAllChoosesEveryTileWhileTheGridHasTheKeyboard() async throws {
        let choice = ChoosingBesideAField.Choice()
        let window = try await showChoosing(choice)
        try await waitUntil("the grid takes the keyboard") { hasGridKeyboard(window) }
        try selectAllFromTheEditMenu(in: window)
        try await waitUntil("both tiles are highlighted") { choice.selection.chosenCount == 2 }
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape clears the highlight") { choice.selection.chosenCount == 0 }
    }

    /// The titles of the menu a right-click opens at a point measured from the view's top left corner.
    private func menuTitles(at point: CGPoint, in view: NSView) throws -> [String] {
        let window = try XCTUnwrap(view.window)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: point.x, y: view.bounds.height - point.y), modifierFlags: [],
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        // The grid's scroll view holds views of its own, which the click reaches first.
        var clickedView = view.hitTest(click.locationInWindow)
        while let current = clickedView {
            if let menu = current.menu(for: click) {
                menu.update()
                return menu.items.map(\.title)
            }
            clickedView = current === view ? nil : current.superview
        }
        return []
    }

    /// With every tile highlighted, a tile's menu had deleted or copied the one clicked alone.
    func testTheMenuOfOneOfSeveralChosenTilesIsForAllOfThem() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text.", "Summary.md": "Text."])
        let library = LibraryModel()
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: LibraryView(library: library, vault: workspace.libraryVault,
                                                       actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                                                       entries: workspace.libraryEntryPresentation { _, _ in }))
        view.sizingOptions = []
        window.contentView = view
        window.showInvisibly()
        windows.append(window)
        let firstTile = CGPoint(x: 90, y: 100)
        try await waitUntil("the first tile has its own menu") { try self.menuTitles(at: firstTile, in: view).contains("Rename…") }
        XCTAssertEqual(try menuTitles(at: CGPoint(x: 600, y: 450), in: view), ["New Note", "New Notebook", "New Base", "New Canvas", "New Folder"],
                       "Beside the tiles")
        try await waitUntil("the grid takes the keyboard") { hasGridKeyboard(window) }
        try selectAllFromTheEditMenu(in: window)
        try await waitUntil("the menu is for both tiles") {
            try self.menuTitles(at: firstTile, in: view) == ["Share…", "Duplicate", "Move to…", "Move to Trash"]
        }
    }
}
#endif
