/**
 * File: ToolbarMenuMadeOnClickTests.swift
 * ---------------------------------------
 * Layer: UI tests
 * Description: The Mac toolbar's menus made on click: their entries see the toolbar's environment and act, and the
 *              menu finds the toolbar item it belongs under, from a click or from the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
@testable import GraphiteUI
import GraphiteTestSupport

private struct ToolbarMenuTestOwnerKey: EnvironmentKey {
    static let defaultValue = "no owner"
}

private extension EnvironmentValues {
    var toolbarMenuTestOwner: String {
        get { self[ToolbarMenuTestOwnerKey.self] }
        set { self[ToolbarMenuTestOwnerKey.self] = newValue }
    }
}

/// An entry that reports the owner its environment names when it is chosen.
private struct OwnerReportingEntry: View {
    let title: String
    let report: (String, String) -> Void
    @Environment(\.toolbarMenuTestOwner) private var owner

    var body: some View {
        Button(title) { report(title, owner) }
    }
}

/// A toolbar of one item whose view is a button, as SwiftUI's toolbar items are hosted.
@MainActor
private final class OneItemToolbar: NSObject, NSToolbarDelegate {
    static let itemIdentifier = NSToolbarItem.Identifier("ToolbarMenuMadeOnClickTests.item")
    let button = NSButton(title: "Format", target: nil, action: nil)

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.itemIdentifier] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.itemIdentifier] }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.view = button
        return item
    }
}

@MainActor
final class ToolbarMenuMadeOnClickTests: XCTestCase {
    func testTheMenuIsMadeInTheToolbarsEnvironmentAndItsEntriesAct() async throws {
        // SwiftUI runs a menu entry's action only once the application exists, which this test's own process has not made.
        _ = NSApplication.shared
        var chosen: [(String, String)] = []
        var environment = EnvironmentValues()
        environment.toolbarMenuTestOwner = "the note in front"
        let menu = ToolbarMenuOpening.menu(of: Group {
            OwnerReportingEntry(title: "Bold") { chosen.append(($0, $1)) }
            OwnerReportingEntry(title: "Italic") { chosen.append(($0, $1)) }
        }, in: environment)

        XCTAssertEqual(menu.items.map(\.title), ["Bold", "Italic"])
        menu.performActionForItem(at: 1)
        // SwiftUI may run the action on a later turn of the main run loop.
        try await waitUntil("the entry acts") { !chosen.isEmpty }
        XCTAssertEqual(chosen.map(\.0), ["Italic"])
        XCTAssertEqual(chosen.map(\.1), ["the note in front"], "the entry reads the toolbar's environment, not the default")
    }

    func testTheMenuFindsTheToolbarItemClickedOrFocused() throws {
        let toolbarDelegate = OneItemToolbar()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let toolbar = NSToolbar(identifier: "ToolbarMenuMadeOnClickTests")
        toolbar.delegate = toolbarDelegate
        window.toolbar = toolbar
        window.showInvisibly()
        defer { window.orderOut(nil) }
        window.layoutIfNeeded()
        window.displayIfNeeded()
        let button = toolbarDelegate.button
        XCTAssertTrue(button.window === window, "the toolbar's item is in the window")

        let centre = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        XCTAssertTrue(ToolbarMenuOpening.toolbarItemView(reachedBy: try mouseUp(at: centre, in: window)) === button)
        let outside = window.contentView!.convert(NSPoint(x: 10, y: 10), to: nil)
        XCTAssertNil(ToolbarMenuOpening.toolbarItemView(reachedBy: try mouseUp(at: outside, in: window)),
                     "a click elsewhere, as an item chosen from the overflow menu, opens the menu at the pointer")

        window.makeFirstResponder(button)
        let space = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, characters: " ",
                                                   charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        XCTAssertTrue(ToolbarMenuOpening.toolbarItemView(reachedBy: space) === button, "pressed from the keyboard")
        XCTAssertNil(ToolbarMenuOpening.toolbarItemView(reachedBy: nil))
    }

    private func mouseUp(at windowPoint: NSPoint, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: windowPoint, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    }
}
#endif
