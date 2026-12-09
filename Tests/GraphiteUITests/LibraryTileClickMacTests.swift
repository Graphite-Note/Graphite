/**
 * File: LibraryTileClickMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A library tile on the Mac answers the mouse as the Finder's icons do: a click highlights it without opening
 *              it, a double-click opens it, and VoiceOver's press opens it too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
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
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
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
}
#endif
