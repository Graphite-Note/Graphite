/**
 * File: MacNoteMoreMenuCoverTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The Mac note's ••• menu offers Cover beside Icon…, with Photos, Files and From Vault, and From Vault opens
 *              the vault's picture picker. Read from the toolbar item's menu form, the menu AppKit holds for the item.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The window's root view over a vault of one note, its toolbar bridged as the app's scene does.
@MainActor
final class MacNoteMoreMenuCoverTests: XCTestCase {
    func testTheMoreMenuOffersCoverBesideIconAndFromVaultOpensTheVaultsPicturePicker() async throws {
        let vault = try TemporaryVault.make(prefix: "MoreMenuCover", files: ["Field Trip.md": "# Field Trip\n\nNotes from the hills.\n"], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Field Trip.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        addTeardownBlock { @MainActor in if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        var moreMenu: NSMenu?
        try await waitUntil("the note's ••• is in the toolbar") {
            window.layoutIfNeeded()
            moreMenu = window.toolbar?.items.first { item in item.label == "More" }?.menuFormRepresentation?.submenu
            return moreMenu?.items.contains { item in item.title == "Cover" } == true
        }
        let menu = try XCTUnwrap(moreMenu)
        let titles = menu.items.map(\.title)
        let iconIndex = try XCTUnwrap(titles.firstIndex(of: "Icon…"), "••• offers \(titles)")
        let coverIndex = try XCTUnwrap(titles.firstIndex(of: "Cover"))
        XCTAssertEqual(coverIndex, iconIndex + 1, "Cover stands beside Icon….")
        let sources = try XCTUnwrap(menu.items[coverIndex].submenu, "Cover is a submenu of where the picture comes from.")
        XCTAssertEqual(sources.items.map(\.title).filter { title in !title.isEmpty }, NoteCoverSource.allCases.map(\.title))

        XCTAssertNil(window.attachedSheet)
        sources.performActionForItem(at: try XCTUnwrap(sources.items.firstIndex { item in item.title == "From Vault" }))
        try await waitUntil("From Vault opens the vault's picture picker") { window.attachedSheet != nil }
    }
}
#endif
