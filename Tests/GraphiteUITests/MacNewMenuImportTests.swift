/**
 * File: MacNewMenuImportTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The Mac sidebar's New menu offers Import…, which opens the file chooser for files to copy into the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The window's root view over a vault of one note, with its toolbar bridged as the app's scene does: the sidebar's New
/// button (a click makes a note, its arrow offers the other kinds) is a toolbar item, a segmented control whose second
/// segment holds the menu. SwiftUI makes the menu's entries when it opens.
@MainActor
final class MacNewMenuImportTests: XCTestCase {
    func testTheSidebarsNewMenuOffersImportWhichOpensTheFileChooser() async throws {
        let vault = try TemporaryVault.make(prefix: "NewMenuImport", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        var newItem: NSToolbarItem?
        var newMenu: NSMenu?
        try await waitUntil("the sidebar's New button is in the toolbar") {
            window.layoutIfNeeded()
            newItem = window.toolbar?.items.first { item in item.label == "New Note" }
            newMenu = newItem?.view.flatMap(Self.arrowMenu(in:))
            return newMenu != nil
        }
        let menu = try XCTUnwrap(newMenu)
        // The automatic menu style made every entry at once for the bar's overflow menu, at each start (2026-12-29).
        XCTAssertTrue(menu.items.isEmpty, "No entry is made before the menu opens: \(menu.items.map(\.title))")
        XCTAssertNil(newItem?.menuFormRepresentation?.submenu, "Nor a second menu for the bar's overflow menu.")
        menu.delegate?.menuNeedsUpdate?(menu)
        let importIndex = try XCTUnwrap(menu.items.firstIndex { item in item.title == "Import…" }, "New offers \(menu.items.map(\.title))")
        // The iPad's and the iPhone's order (`CreatableItem.offered`): the documents, then Import…, then New Folder.
        XCTAssertGreaterThan(importIndex, try XCTUnwrap(menu.items.firstIndex { item in item.title == "New Note" }))
        XCTAssertLessThan(importIndex, try XCTUnwrap(menu.items.firstIndex { item in item.title == "New Folder" }), "As the iPad's New lists them.")
        XCTAssertFalse(workspace.isChoosingFilesToImport)
        menu.performActionForItem(at: importIndex)
        try await waitUntil("Import… asks for the file chooser") { workspace.isChoosingFilesToImport }
    }

    /// The menu under the arrow of the split button inside `view`.
    private static func arrowMenu(in view: NSView) -> NSMenu? {
        if let control = view as? NSSegmentedControl { return (0..<control.segmentCount).lazy.compactMap(control.menu(forSegment:)).first }
        return view.subviews.lazy.compactMap(arrowMenu(in:)).first
    }
}
#endif
