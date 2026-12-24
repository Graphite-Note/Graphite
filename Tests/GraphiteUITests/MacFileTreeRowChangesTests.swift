/**
 * File: MacFileTreeRowChangesTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A folder of the Mac's file tree listed again changes only the rows that came or went.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

final class FileTreeRowChangeTests: XCTestCase {
    func testOnlyTheRowsThatCameOrWentChange() throws {
        let change = try XCTUnwrap(FileTreeRowChange(from: ["a", "b", "d"], to: ["a", "c", "d", "e"]))
        XCTAssertEqual(change.removed, IndexSet(integer: 1))
        XCTAssertEqual(change.inserted, IndexSet([1, 3]))
    }

    func testRowsInAnotherOrderAreListedAgainAsAWhole() {
        XCTAssertNil(FileTreeRowChange(from: ["a", "b"], to: ["b", "a"]))
        XCTAssertNil(FileTreeRowChange(from: [Int](), to: Array(0...FileTreeRowChange.maximumRowCount)), "Thousands of rows are.")
    }
}

@MainActor
final class MacFileTreeRowChangesTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    private func entries(_ names: [String], folders: Set<String> = ["Course"]) throws -> [VaultEntry] {
        try names.map { name in VaultEntry(path: try VaultPath(name), isDirectory: folders.contains(name), size: 1, modified: .distantPast) }
    }

    /// The tree of a vault with a folder and notes, in a window.
    private func showTree(files: [String: String]) async throws -> (FileTreeController, FileTreeOutlineView) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.store = VaultStore(root: try TemporaryVault.make(prefix: "FileTreeRows", files: files, for: self).root)
        let controller = FileTreeController(workspace: workspace)
        let scrollView = controller.makeScrollView()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        window.showInvisibly()
        windows.append(window)
        return (controller, try XCTUnwrap(controller.outlineView))
    }

    private func titles(_ outlineView: NSOutlineView) -> [String] {
        (0..<outlineView.numberOfRows).compactMap { row in (outlineView.item(atRow: row) as? FileTreeNode)?.path.rawValue }
    }

    func testANewNoteAtTheRootLeavesTheOtherRowsAndTheUnfoldedFolderAsTheyWere() async throws {
        let (controller, outlineView) = try await showTree(files: ["Course/Week 1.md": "1", "Course/Week 2.md": "2"])
        var state = FileTreeController.State(rootEntries: try entries(["Course", "Beta.md"]))
        controller.update(state)
        outlineView.expandItem(outlineView.item(atRow: 0))
        try await waitUntil("the folder's notes are listed") { outlineView.numberOfRows == 4 }
        let reloads = outlineView.fullReloadCount

        state.expandedFolders = controller.workspace.expandedFolders
        state.rootEntries = try entries(["Course", "Alpha.md", "Beta.md"])
        controller.update(state)
        XCTAssertEqual(titles(outlineView), ["Course", "Course/Week 1.md", "Course/Week 2.md", "Alpha.md", "Beta.md"])
        state.rootEntries = try entries(["Course", "Alpha.md"])
        controller.update(state)
        XCTAssertEqual(titles(outlineView), ["Course", "Course/Week 1.md", "Course/Week 2.md", "Alpha.md"])
        XCTAssertEqual(outlineView.fullReloadCount, reloads, "The whole tree was loaded again for one note.")
    }

    func testANoteAddedToAnUnfoldedFolderComesInAtItsPlace() async throws {
        let (controller, outlineView) = try await showTree(files: ["Course/Week 1.md": "1", "Course/Week 3.md": "3"])
        var state = FileTreeController.State(rootEntries: try entries(["Course"]), expandedFolders: [try VaultPath("Course")])
        controller.update(state)
        try await waitUntil("the folder's notes are listed") { outlineView.numberOfRows == 3 }
        let store = try XCTUnwrap(controller.workspace.store)
        _ = try await store.save(Data("2".utf8), at: try VaultPath("Course/Week 2.md"), expecting: .absent)
        state.folderListingVersions = [try VaultPath("Course"): 1]
        controller.update(state)
        try await waitUntil("the new note shows") { self.titles(outlineView) == ["Course", "Course/Week 1.md", "Course/Week 2.md", "Course/Week 3.md"] }
    }

    /// A filter that is cleared unfolds again every folder that was unfolded before it: each laid the rows out for itself.
    func testManyFoldersUnfoldedAtOnceAreLaidOutTogether() async throws {
        let folders = (0..<60).map { number in String(format: "Folder %02d", number) }
        let (controller, outlineView) = try await showTree(files: Dictionary(uniqueKeysWithValues: folders.map { folder in (folder + "/Note.md", "text") }))
        let foldedState = FileTreeController.State(rootEntries: try entries(folders, folders: Set(folders)))
        var unfoldedState = foldedState
        unfoldedState.expandedFolders = Set(try folders.map { folder in try VaultPath(folder) })
        controller.update(unfoldedState)
        try await waitUntil("the folders' notes are listed") { outlineView.numberOfRows == 120 }
        controller.update(foldedState)
        XCTAssertEqual(outlineView.numberOfRows, 60)

        let resizes = ViewResizeCounter(of: outlineView)
        controller.update(unfoldedState)
        outlineView.layoutSubtreeIfNeeded()
        XCTAssertEqual(outlineView.numberOfRows, 120)
        XCTAssertEqual(titles(outlineView).prefix(3), ["Folder 00", "Folder 00/Note.md", "Folder 01"])
        XCTAssertLessThan(resizes.count, 10, "The rows were laid out for each folder.")
    }
}

/// Counts how often a view took another size, which an outline view does each time it lays out its rows after some came.
@MainActor
final class ViewResizeCounter {
    private(set) var count = 0
    private var observation: (any NSObjectProtocol)?

    init(of view: NSView) {
        view.postsFrameChangedNotifications = true
        observation = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.count += 1 }
        }
    }

    isolated deinit {
        if let observation { NotificationCenter.default.removeObserver(observation) }
    }
}
#endif
