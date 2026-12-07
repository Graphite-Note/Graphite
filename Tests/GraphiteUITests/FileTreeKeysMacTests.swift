/**
 * File: FileTreeKeysMacTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac file tree answers Finder's keys on its selected row: Return renames in the row, ⌘⌫ moves the
 *              item to the vault's trash at once and Edit › Undo puts it back, and deleting for good still asks first. The
 *              File menu's file commands act on that row while the tree has the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-07 in a Debug copy of the Mac app: Return and ⌘⌫ on a selected row did nothing, and Delete always asked in
/// a dialog (`Docs/Mac-UX-todo.md` section 2).
@MainActor
final class FileTreeKeysMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    func testOnlyReturnOrEnterAloneAndCommandDeleteAreTheTreesKeys() {
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.returnKeyCode, modifiers: []), .rename)
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.keypadEnterKeyCode, modifiers: [.numericPad]), .rename,
                       "The keypad's Enter carries the keypad's flag, which is no modifier.")
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.returnKeyCode, modifiers: .command), "⌘Return opens in a new tab elsewhere.")
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: .command), .delete)
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: []), "Delete alone is type-select's, as in Finder.")
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: [.command, .option]))
    }

    func testReturnRenamesTheSelectedRowInPlace() async throws {
        let (_, _, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        try press(FileTreeKey.returnKeyCode, modifiers: [], onRow: 0, of: outlineView)
        let fieldEditor = try XCTUnwrap(outlineView.window?.firstResponder as? NSTextView, "Return starts the row's name field.")
        XCTAssertEqual(fieldEditor.string, "Lecture")
    }

    func testCommandDeleteMovesToTheVaultsTrashAtOnceAndEditUndoPutsItBack() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        workspace.vaultSettings.deletionMethod = .vaultTrash
        let lecture = vault.appendingPathComponent("Lecture.md")
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the note is in the vault's trash") { !FileManager.default.fileExists(atPath: lecture.path) }
        XCTAssertNil(workspace.pendingDeletion, "No dialog: Edit › Undo takes it back.")
        let history = try XCTUnwrap(outlineView.undoManager, "The tree reaches the window's history, as ⌘Z does.")
        try await waitUntil("Edit › Undo names the deletion") { history.canUndo }
        XCTAssertEqual(history.undoActionName, "Delete “Lecture”")

        history.undo()
        try await waitUntil("Undo puts the note back") { FileManager.default.fileExists(atPath: lecture.path) }
    }

    func testCommandDeleteStillAsksBeforeDeletingForGood() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md"])
        workspace.vaultSettings.deletionMethod = .permanent
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the deletion waits for an answer") { workspace.pendingDeletion != nil }
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture.md").path))
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .permanent), "Delete Immediately…")
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .vaultTrash), "Move to Trash")
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .systemTrash), "Move to Trash")
    }

    func testTheFileMenuActsOnTheTreesRowOnlyWhileTheTreeHasTheKeyboard() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        let commandDelete = KeyboardShortcut(.delete, modifiers: .command)
        outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        outlineView.window?.makeFirstResponder(outlineView)
        try await waitUntil("the File menu acts on the selected row") { workspace.fileTreeKeyboardSelection?.path.name == "Notes.md" }
        let rowTarget = try XCTUnwrap(workspace.fileMenuTarget)
        XCTAssertTrue(rowTarget.isTreeRow)
        XCTAssertEqual(FileMenuTarget.shortcut(commandDelete, while: rowTarget, orElse: nil), commandDelete, "File › Move to Trash answers ⌘⌫.")

        outlineView.window?.makeFirstResponder(nil)
        XCTAssertNil(workspace.fileTreeKeyboardSelection, "The tree no longer has the keyboard.")
        try await waitUntil("the note the row opened is in front") { workspace.selection?.name == "Notes.md" }
        let fileInFront = try XCTUnwrap(workspace.fileMenuTarget, "The note the row opened is in front.")
        XCTAssertEqual(fileInFront.path.name, "Notes.md")
        XCTAssertFalse(fileInFront.isTreeRow)
        XCTAssertNil(FileMenuTarget.shortcut(commandDelete, while: fileInFront, orElse: nil), "⌘⌫ is the text's again, deleting to the line's start.")
    }

    // MARK: Support

    private func press(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags, onRow row: Int, of outlineView: NSOutlineView) throws {
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.window?.makeFirstResponder(outlineView)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                                   windowNumber: outlineView.window?.windowNumber ?? 0, context: nil, characters: "",
                                                   charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        outlineView.keyDown(with: event)
    }

    private func showTree(files: [String]) async throws -> (WorkspaceModel, URL, NSOutlineView) {
        let vault = try TemporaryVault.make(prefix: "TreeKeysVault", for: self).root
        for file in files { try Data("# \(file)\n".utf8).write(to: vault.appendingPathComponent(file)) }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        await workspace.refreshDirectory()
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { sidebar })
        window.showInvisibly()
        windows.append(window)
        var outlineView: NSOutlineView?
        try await waitUntil("the tree lists the files") {
            outlineView = Self.allViews(in: window.contentView).lazy.compactMap { view in view as? FileTreeOutlineView }.first
            return outlineView?.numberOfRows == files.count
        }
        return (workspace, vault, try XCTUnwrap(outlineView))
    }

    private static func allViews(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return [view] + view.subviews.flatMap(allViews)
    }
}
#endif
