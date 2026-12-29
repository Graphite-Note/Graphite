/**
 * File: SidebarWaitingForFilesMacTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The Mac's sidebar while its vault reopens or its root is being listed: the wheel with no list around it, then
 *              the file tree; a list as ever for a search and with no vault to reopen, and a search typed meanwhile stays.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A SwiftUI list has every kind of row it can hold prepared before it shows the first, which each start did for the wheel
/// alone (Docs/Snappiness-Mac-todo.md section 13).
@MainActor
final class SidebarWaitingForFilesMacTests: XCTestCase {
    /// What the root view tells the sidebar: the name of the vault being reopened, nil once it is open or could not be.
    @MainActor @Observable
    final class Reopening {
        var vaultName: String?
        init(vaultName: String?) { self.vaultName = vaultName }
    }

    private struct SidebarOfAWindow: View {
        let workspace: WorkspaceModel
        let reopening: Reopening

        var body: some View {
            NavigationStack {
                VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
            }
            .environment(\.vaultNameBeingRestored, reopening.vaultName)
        }
    }

    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
        try await super.tearDown()
    }

    private func showSidebar(of workspace: WorkspaceModel, reopening: Reopening) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SidebarOfAWindow(workspace: workspace, reopening: reopening))
        window.showInvisibly()
        self.window = window
        return window
    }

    /// A workspace whose vault is open and whose root nobody has listed yet.
    private func workspaceBeforeItsRootIsListed() throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "SidebarWaiting", files: ["Folder/Inside.md": "flour", "Note.md": "flour"], for: self).root
            .resolvingSymlinksInPath()
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        workspace.preferences.library.presentation = .list
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        XCTAssertFalse(workspace.listings.hasListedRoot)
        return workspace
    }

    private static func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView?) -> [Kind] {
        guard let view else { return [] }
        return (view as? Kind).map { [$0] } ?? view.subviews.flatMap { subview in views(kind, in: subview) }
    }

    /// The turning wheels of the list, without the small one beside the vault's name and the bar, which tell of the index.
    private static func wheels(in window: NSWindow) -> [NSProgressIndicator] {
        views(NSProgressIndicator.self, in: window.contentView).filter { indicator in indicator.style == .spinning && indicator.controlSize == .regular }
    }

    private func waitForTheWheelAlone(in window: NSWindow, _ moment: String) async throws {
        try await waitUntil("the wheel is shown \(moment)") {
            window.layoutIfNeeded()
            return !Self.wheels(in: window).isEmpty
        }
        XCTAssertTrue(Self.views(NSTableView.self, in: window.contentView).isEmpty, "No list is made for the wheel \(moment).")
        let wheel = try XCTUnwrap(Self.wheels(in: window).first)
        XCTAssertTrue(wheel.isAccessibilityElement(), "VoiceOver finds the wheel \(moment).")
        XCTAssertEqual(wheel.accessibilityRole(), .busyIndicator, "VoiceOver says that the sidebar is busy \(moment).")
    }

    private func waitForTheFileTree(in window: NSWindow) async throws {
        try await waitUntil("the file tree lists the root") {
            window.layoutIfNeeded()
            return Self.views(FileTreeOutlineView.self, in: window.contentView).first.map { tree in tree.numberOfRows >= 2 } == true
        }
        XCTAssertTrue(Self.wheels(in: window).isEmpty, "The wheel is gone.")
    }

    func testTheWheelAloneIsShownWhileTheVaultReopensAndThenTheFileTree() async throws {
        let vault = try TemporaryVault.make(prefix: "SidebarReopening", files: ["Folder/Inside.md": "text", "Note.md": "text"], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let reopening = Reopening(vaultName: "Vault")
        let window = showSidebar(of: workspace, reopening: reopening)
        try await waitForTheWheelAlone(in: window, "while the vault reopens")

        try await workspace.openFolderAsVault(vault)
        reopening.vaultName = nil

        try await waitForTheFileTree(in: window)
        let tree = try XCTUnwrap(Self.views(FileTreeOutlineView.self, in: window.contentView).first)
        XCTAssertFalse(tree.registeredDraggedTypes.isEmpty, "Files can be dropped on the list.")

        let otherVault = try TemporaryVault.make(prefix: "SidebarOther", files: ["A.md": "", "B.md": "", "C.md": "", "D.md": ""], for: self).root
        try await workspace.openFolderAsVault(otherVault)

        try await waitUntil("the other vault's files are listed") {
            window.layoutIfNeeded()
            return Self.views(FileTreeOutlineView.self, in: window.contentView).first?.numberOfRows == 4
        }
        XCTAssertTrue(Self.wheels(in: window).isEmpty, "The wheel does not stay after a change of vault.")
    }

    func testAVaultThatCannotBeOpenedLeavesNoWheel() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let reopening = Reopening(vaultName: "Gone")
        let window = showSidebar(of: workspace, reopening: reopening)
        try await waitForTheWheelAlone(in: window, "while the vault reopens")

        reopening.vaultName = nil

        try await waitUntil("the sidebar says that no vault is open") {
            window.layoutIfNeeded()
            return Self.wheels(in: window).isEmpty
                && !Self.views(NSTableView.self, in: window.contentView).isEmpty
        }
    }

    func testTheWheelAloneIsShownUntilTheRootIsListed() async throws {
        let workspace = try workspaceBeforeItsRootIsListed()
        let window = showSidebar(of: workspace, reopening: Reopening(vaultName: nil))
        try await waitForTheWheelAlone(in: window, "before the root is listed")

        workspace.sidebarSearch.query = "flour"
        try await waitUntil("a search has its list") {
            window.layoutIfNeeded()
            return !Self.views(NSTableView.self, in: window.contentView).isEmpty
        }
        workspace.sidebarSearch.query = ""
        try await waitUntil("the list goes with the search") {
            window.layoutIfNeeded()
            return Self.views(NSTableView.self, in: window.contentView).isEmpty
        }
        workspace.expandedFolders.insert(try VaultPath("Folder"))
        await workspace.listings.listAgain()

        try await waitForTheFileTree(in: window)
        try await waitUntil("the folder left open shows its note") {
            window.layoutIfNeeded()
            return Self.views(FileTreeOutlineView.self, in: window.contentView).first?.numberOfRows == 3
        }
    }

    func testASearchTypedBeforeTheRootIsListedKeepsItsFieldAndItsLetters() async throws {
        let workspace = try workspaceBeforeItsRootIsListed()
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        var found: NSSearchField?
        try await waitUntil("the search field is in the toolbar") {
            window.layoutIfNeeded()
            found = window.toolbar?.items.lazy.compactMap { item in
                (item as? NSSearchToolbarItem)?.searchField ?? Self.views(NSSearchField.self, in: item.view).first
            }.first
            return found?.window === window
        }
        let searchField = try XCTUnwrap(found)
        XCTAssertTrue(window.makeFirstResponder(searchField))
        let editor = try XCTUnwrap(searchField.currentEditor() as? NSTextView)
        editor.insertText("flo", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitUntil("the letters reach the sidebar") { workspace.sidebarSearch.query == "flo" }

        await workspace.listings.listAgain()
        window.layoutIfNeeded()
        editor.insertText("ur", replacementRange: NSRange(location: NSNotFound, length: 0))

        try await waitUntil("the rest is typed in the same field") { workspace.sidebarSearch.query == "flour" }
        XCTAssertTrue(window.firstResponder === editor, "The field keeps the keyboard: \(String(describing: window.firstResponder))")
        XCTAssertEqual(searchField.stringValue, "flour")
    }
}
#endif
