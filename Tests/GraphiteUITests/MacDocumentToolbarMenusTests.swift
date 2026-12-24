/**
 * File: MacDocumentToolbarMenusTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The Mac toolbar's menus of a PDF, a canvas and a base are made only when they are opened, for the page shown
 *              then, and their entries act.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacDocumentToolbarMenusTests: XCTestCase {
    func testAPDFsMenusAreMadeWhenOpenedForThePageShownThen() async throws {
        let (workspace, window, madeMenus) = try await window(showing: "Slides.pdf")
        let session = try XCTUnwrap(workspace.pdfSession)
        XCTAssertEqual(session.pageCount, 3)
        XCTAssertTrue(madeMenus.menus.isEmpty, "No menu is made while none is opened.")

        let more = try await madeMenus.menu(ofItem: "More", withEntry: "Rotate Left", in: window)
        for entry in ["Rotate Right", "Duplicate Page", "Export Page…", "Quick Switcher…", "Command Palette…", "Focus"] {
            XCTAssertTrue(more.items.contains { item in item.title == entry }, "More offers \(entry): \(more.items.map(\.title))")
        }

        let addPage = try await madeMenus.menu(ofItem: "Add Page", withEntry: "Import Pages from PDF…", in: window)
        let before = try XCTUnwrap(addPage.items.first { item in item.title == "Before This Page" }?.submenu)
        XCTAssertTrue(before.items.contains { item in item.title == PaperTemplate.grid.title })
        addPage.performActionForItem(at: try XCTUnwrap(addPage.items.firstIndex { item in item.title == PaperTemplate.grid.title }))
        try await waitUntil("Add Page added a page") { session.pageCount == 4 }
        XCTAssertEqual(madeMenus.menus.count, 2, "A changed PDF makes no menu by itself.")
    }

    func testACanvassAndABasesMoreMenusAreMadeWhenOpened() async throws {
        let (workspace, window, madeMenus) = try await window(showing: "Board.canvas")
        XCTAssertNotNil(workspace.canvasSession)
        let canvasMenu = try await madeMenus.menu(ofItem: "More", withEntry: "Zoom to Fit", in: window)
        XCTAssertTrue(canvasMenu.items.contains { item in item.title == "Quick Switcher…" })

        await workspace.open(try VaultPath("Files.base"), placement: .currentTab)
        try await waitUntil("the base is shown") { workspace.canvasSession == nil }
        let windowMenu = try await madeMenus.menu(ofItem: "More", withEntry: "Quick Switcher…", in: window)
        XCTAssertFalse(windowMenu.items.contains { item in item.title == "Zoom to Fit" }, "The window's own menu, not the canvas's.")
    }

    private func window(showing path: String) async throws -> (WorkspaceModel, NSWindow, MadeToolbarMenus) {
        let vault = try TemporaryVault.make(prefix: "ToolbarMenus", files: ["Board.canvas": #"{"nodes":[],"edges":[]}"#, "Files.base": "views:\n  - type: table\n    name: All\n"],
                                            for: self).root
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: vault.appendingPathComponent("Slides.pdf"))
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath(path), placement: .currentTab)
        let madeMenus = MadeToolbarMenus()
        return (workspace, try madeMenus.show(workspace, for: self), madeMenus)
    }
}
#endif
