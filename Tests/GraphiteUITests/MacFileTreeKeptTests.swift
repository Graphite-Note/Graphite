/**
 * File: MacFileTreeKeptTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac's file tree comes back from Tags or a search as it was, with what changed meanwhile, and goes with its window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacFileTreeKeptTests: XCTestCase {
    private struct Sidebar {
        let workspace: WorkspaceModel
        let window: NSWindow
        let vault: URL

        @MainActor var tree: FileTreeOutlineView? {
            window.layoutIfNeeded()
            return Self.firstTree(in: window.contentView)
        }

        @MainActor private static func firstTree(in view: NSView?) -> FileTreeOutlineView? {
            guard let view else { return nil }
            return view as? FileTreeOutlineView ?? view.subviews.lazy.compactMap { subview in firstTree(in: subview) }.first
        }
    }

    /// 60 notes and a folder of two, which is open, in a sidebar that shows about 20 rows.
    private func openSidebar() async throws -> Sidebar {
        var files = ["Folder/One.md": "1", "Folder/Two.md": "2"]
        for number in 10..<70 { files["Note \(number).md"] = "#exam" }
        let vault = try TemporaryVault.make(prefix: "MacFileTreeKept", files: files, for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        workspace.expandedFolders.insert(try VaultPath("Folder"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        window.contentView = NSHostingView(rootView: NavigationStack {
            VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        }.defaultAppStorage(device.defaults))
        window.showInvisibly()
        let sidebar = Sidebar(workspace: workspace, window: window, vault: vault)
        try await waitUntil("the files and the open folder's are listed") { sidebar.tree?.numberOfRows == 63 }
        return sidebar
    }

    func testTheTreeComesBackFromTagsAtItsPlaceWithTheFilesMadeMeanwhile() async throws {
        let sidebar = try await openSidebar()
        let tree = try XCTUnwrap(sidebar.tree)
        let clipView = try XCTUnwrap(tree.enclosingScrollView?.contentView)
        clipView.scroll(to: NSPoint(x: 0, y: 600))
        let placeBefore = clipView.bounds.minY

        sidebar.workspace.sidePanels.sidebarPanel = .tags
        try await waitUntil("Tags takes the tree's place") { sidebar.tree == nil }
        try Data("new".utf8).write(to: sidebar.vault.appendingPathComponent("Note 70.md"))
        await sidebar.workspace.listings.listAgain()
        sidebar.workspace.sidePanels.sidebarPanel = .files

        try await waitUntil("the tree is back with the new file") { sidebar.tree?.numberOfRows == 64 }
        XCTAssertTrue(sidebar.tree === tree, "The same tree, not one made and listed again.")
        XCTAssertEqual(try XCTUnwrap(tree.enclosingScrollView?.contentView).bounds.minY, placeBefore, accuracy: 1)
    }

    func testAnotherVaultHasATreeOfItsOwn() async throws {
        let sidebar = try await openSidebar()
        let tree = try XCTUnwrap(sidebar.tree)
        let otherVault = try TemporaryVault.make(prefix: "MacFileTreeKeptOther", files: ["A.md": "", "B.md": ""], for: self).root

        sidebar.workspace.sidePanels.sidebarPanel = .tags
        try await waitUntil("Tags takes the tree's place") { sidebar.tree == nil }
        try await sidebar.workspace.openFolderAsVault(otherVault)
        sidebar.workspace.sidePanels.sidebarPanel = .files

        try await waitUntil("the other vault's files are listed") { sidebar.tree?.numberOfRows == 2 }
        XCTAssertFalse(sidebar.tree === tree)
    }

    func testANameBeingTypedAsTheTreeLeavesDoesNotHoldTheNextTree() async throws {
        let sidebar = try await openSidebar()
        sidebar.workspace.requestRename(try VaultPath("Note 10.md"))
        sidebar.workspace.sidePanels.sidebarPanel = .tags
        try await waitUntil("Tags takes the tree's place") { sidebar.tree == nil }
        try Data("new".utf8).write(to: sidebar.vault.appendingPathComponent("Note 70.md"))
        await sidebar.workspace.listings.listAgain()

        sidebar.workspace.sidePanels.sidebarPanel = .files

        try await waitUntil("the tree lists the new file") { sidebar.tree?.numberOfRows == 64 }
    }
}
#endif
