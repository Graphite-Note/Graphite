/**
 * File: FileListPadUndoHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The iPad's sidebar in a regular-width window: deleting from a row's menu acts at once and shows the Undo bar,
 *              Undo puts the file back, the window's undo history holds the step, the rows have swipe actions and a preview
 *              above their menu, and Select moves or deletes several files with one Undo.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The whole window at an iPad's width, read through the accessibility tree. Needs an iPad simulator: the sidebar takes its
/// iPad form only there. Nothing plays sound.
@MainActor
final class FileListPadUndoHostedTests: SettingsHostedTestCase {
    private var vaultFolder: URL!

    private func openSidebar(files: [String: String]) async throws -> (WorkspaceModel, UIViewController) {
        vaultFolder = try TemporaryVault.make(prefix: "FileListPadUndo", files: files, for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vaultFolder)
        // A move waits for the vault to be read, as its notes' links are updated with it.
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished }
        // The vault's own trash is always a place Undo reaches, wherever the temporary folder is.
        workspace.vaultSettings.deletionMethod = .vaultTrash
        workspace.vaultSettings.confirmsDeletion = true
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1180, height: 820), horizontalSizeClass: .regular)
        try await showSidebar(in: controller)
        // The iPad lists notes without `.md`, as the iPhone does, and VoiceOver reads the name shown.
        try await waitUntil("the files are listed", timeoutSeconds: 15) {
            self.find(in: controller) { object in object.accessibilityLabel == "Soup" } != nil
        }
        return (workspace, controller)
    }

    private func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: vaultFolder.appendingPathComponent(relativePath).path)
    }

    private func undoButton(in controller: UIViewController) async throws -> NSObject {
        try await element(in: controller, "the Undo button") { object in object.accessibilityLabel == "Undo" && object.accessibilityTraits.contains(.button) }
    }

    func testDeletingFromTheSidebarActsAtOnceAndUndoPutsTheFileBack() async throws {
        let (workspace, controller) = try await openSidebar(files: ["Soup.md": "# Soup\n", "Bread.md": "# Bread\n"])
        workspace.perform(.delete, on: try VaultPath("Soup.md"), fromFileList: true)
        try await waitUntil("the file is gone", timeoutSeconds: 15) { !self.exists("Soup.md") }
        XCTAssertNil(workspace.deletionQuestions.item, "Nothing asks first when the Undo bar can be seen.")
        let undo = try await undoButton(in: controller)
        XCTAssertGreaterThanOrEqual(undo.accessibilityFrame.height, 43.9, "Undo is a fingertip-sized target.")

        await follow(undo)
        try await waitUntil("the file is back", timeoutSeconds: 15) { self.exists("Soup.md") }
        XCTAssertNil(workspace.errorMessage)
    }

    func testTheStepIsInTheWindowsUndoHistoryUntilTheBarsUndoTakesIt() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's sidebar and its Undo bar.
        let (workspace, controller) = try await openSidebar(files: ["Soup.md": "# Soup\n", "Bread.md": "# Bread\n"])
        let history = try XCTUnwrap(controller.undoManager, "The window has an undo history.")
        workspace.perform(.delete, on: try VaultPath("Soup.md"), fromFileList: true)
        try await waitUntil("the file is gone", timeoutSeconds: 15) { !self.exists("Soup.md") }
        try await waitUntil("the step is in the history", timeoutSeconds: 5) { history.canUndo }
        XCTAssertEqual(history.undoActionName, "Delete “Soup”")

        // Edit > Undo, Command-Z and the three-finger swipe ask this history when no text view or PDF answers first.
        history.undo()
        try await waitUntil("the file is back", timeoutSeconds: 15) { self.exists("Soup.md") }
        XCTAssertFalse(history.canUndo)
        XCTAssertNil(workspace.fileUndo.offer)
    }

    func testTheNoteTextViewKeepsItsOwnHistory() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's sidebar and its Undo bar.
        let (workspace, controller) = try await openSidebar(files: ["Soup.md": "# Soup\n"])
        await workspace.open(try VaultPath("Soup.md"))
        let textView = UITextView()
        controller.view.addSubview(textView)
        defer { textView.removeFromSuperview() }
        let textHistory = try XCTUnwrap(textView.undoManager)
        XCTAssertFalse(textHistory === controller.undoManager, "A text view keeps a history of its own, apart from the window's.")
        workspace.fileUndo.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        try await waitUntil("the step is in the window's history", timeoutSeconds: 5) { controller.undoManager?.canUndo == true }
        XCTAssertFalse(textHistory.canUndo, "A file action is not a step of a text view's history.")
    }

    func testPermanentDeletionStillAsksFirst() async throws {
        let (workspace, _) = try await openSidebar(files: ["Soup.md": "# Soup\n"])
        workspace.vaultSettings.deletionMethod = .permanent
        workspace.perform(.delete, on: try VaultPath("Soup.md"), fromFileList: true)
        try await waitUntil("the question is asked", timeoutSeconds: 5) { workspace.deletionQuestions.item != nil }
        XCTAssertTrue(exists("Soup.md"))
    }

    func testTheLibraryStillAsksFirstAwayFromTheSidebarsUndoBar() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's sidebar and its Undo bar.
        let (workspace, _) = try await openSidebar(files: ["Soup.md": "# Soup\n"])
        let entry = VaultEntry(path: try VaultPath("Soup.md"), isDirectory: false, size: 0, modified: .distantPast)
        let actions = workspace.libraryEntryPresentation { _, _ in }.accessibilityActions(entry)
        try XCTUnwrap(actions.first { libraryAction in libraryAction.action == .delete }).perform()
        try await waitUntil("the question is asked", timeoutSeconds: 5) { workspace.deletionQuestions.item != nil }
        XCTAssertTrue(exists("Soup.md"))
    }

    func testTheCommandPaletteStillAsksFirst() async throws {
        let (workspace, _) = try await openSidebar(files: ["Soup.md": "# Soup\n"])
        await workspace.requestDeletion(of: try VaultPath("Soup.md"))
        XCTAssertNotNil(workspace.deletionQuestions.item)
        XCTAssertTrue(exists("Soup.md"))
    }

    func testARowOfTheSidebarHasTheSwipeActionsOfThePhone() async throws {
        // Before iOS 27 the list shows its swipe actions to a real swipe alone; seen by hand on iPadOS 26.5.
        guard #available(iOS 27, *) else { return }
        let (_, controller) = try await openSidebar(files: ["Soup.md": "# Soup\n", "Bread.md": "# Bread\n"])
        let row = try await element(in: controller, "the Soup row") { object in object.accessibilityLabel == "Soup" }
        let names = collectionCellActionNames(containing: row)
        XCTAssertTrue(names.contains("Delete"), "Delete: \(names)")
        XCTAssertTrue(names.contains("Move to…"), "Move: \(names)")
    }

    func testSelectDeletesSeveralFilesWithOneUndo() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's sidebar and its Undo bar.
        let (workspace, controller) = try await openSidebar(files: ["Soup.md": "# Soup\n", "Bread.md": "# Bread\n", "Tea.md": "# Tea\n"])
        workspace.pickedSidebarFiles = [try VaultPath("Soup.md"), try VaultPath("Bread.md")]
        let delete = try await element(in: controller, "the Delete button") { object in
            object.accessibilityLabel == "Delete" && object.accessibilityTraits.contains(.button)
        }
        await follow(delete)
        try await waitUntil("both files are gone", timeoutSeconds: 15) { !self.exists("Soup.md") && !self.exists("Bread.md") }
        XCTAssertTrue(exists("Tea.md"))
        // Picking ends once the whole batch is done, a moment after its last file goes.
        try await waitUntil("selecting is over", timeoutSeconds: 15) { workspace.pickedSidebarFiles == nil }
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Deleted 2 items")

        await follow(try await undoButton(in: controller))
        try await waitUntil("both files are back", timeoutSeconds: 15) { self.exists("Soup.md") && self.exists("Bread.md") }
    }

    func testSelectMovesSeveralFilesWithOneUndo() async throws {
        let (workspace, _) = try await openSidebar(files: ["Soup.md": "# Soup\n", "Bread.md": "# Bread\n", "Archive/Old.md": "# Old\n"])
        await workspace.move([try VaultPath("Soup.md"), try VaultPath("Bread.md")], into: try VaultPath("Archive"))
        XCTAssertTrue(exists("Archive/Soup.md") && exists("Archive/Bread.md"))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved 2 items to Archive")
        await workspace.undoLastFileAction()
        XCTAssertTrue(exists("Soup.md") && exists("Bread.md"))
    }

    // MARK: Helpers

    /// The names of the custom actions of the collection view cell that holds `row`: where the list puts a row's swipe actions.
    private func collectionCellActionNames(containing row: NSObject) -> [String] {
        guard let window else { return [] }
        let center = CGPoint(x: row.accessibilityFrame.midX, y: row.accessibilityFrame.midY)
        var cells: [UICollectionViewCell] = []
        func collect(_ view: UIView) {
            if let cell = view as? UICollectionViewCell { cells.append(cell) }
            view.subviews.forEach(collect)
        }
        collect(window)
        let cell = cells.first { cell in cell.convert(cell.bounds, to: nil).contains(center) }
        let own = (cell?.accessibilityCustomActions ?? []).map(\.name)
        let inner = accessibilityElements(in: cell ?? UIView()).flatMap { object in (object.accessibilityCustomActions ?? []).map(\.name) }
        return own + inner
    }
}
#endif
