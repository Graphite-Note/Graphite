/**
 * File: FileTreeRowNamingTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The iPad's and the iPhone's file list name items in its rows: where a new item's field goes, what a
 *              rename starts with, and that Return on a name the folder has keeps the field.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class FileTreeRowNamingTests: XCTestCase {
    /// The field moves up with the keyboard, to a quarter of the part of the list that stays in sight.
    func testTheFieldIsPutInThePartOfTheListAboveTheKeyboard() {
        let listFrame = CGRect(x: 0, y: 100, width: 320, height: 800)
        func place(_ keyboardTop: CGFloat) -> CGFloat { FileTreeRowNamingList.fieldPlaceBeforeTheListShrinks(listFrame: listFrame, keyboardTop: keyboardTop) }
        XCTAssertEqual(place(500), 0.125, accuracy: 0.001, "400 of 800 points stay in sight: the field stands 100 points down.")
        XCTAssertEqual(place(1_000), 0.25, accuracy: 0.001, "A keyboard below the list covers none of it.")
        XCTAssertEqual(place(50), 0, accuracy: 0.001)
        XCTAssertEqual(FileTreeRowNamingList.fieldPlaceBeforeTheListShrinks(listFrame: .zero, keyboardTop: 500), 0.25, accuracy: 0.001)
    }

    private func row(_ path: String, depth: Int, isFolder: Bool = false) throws -> FileTreeRow {
        FileTreeRow(entry: VaultEntry(path: try VaultPath(path), isDirectory: isFolder, size: 0, modified: Date(timeIntervalSince1970: 0)), depth: depth)
    }

    /// A new folder's field is the folder's first row; a new file's is where the folder's files begin, after its
    /// folders and what they show, at the depth of the folder's contents.
    func testANewItemsFieldGoesFirstForAFolderAndWhereTheFilesBeginForAFile() throws {
        let rows = [try row("Courses", depth: 0, isFolder: true), try row("Courses/Labs", depth: 1, isFolder: true),
                    try row("Courses/Labs/Lab 1.md", depth: 2), try row("Courses/Week 1.md", depth: 1), try row("Root.md", depth: 0)]
        let courses = try VaultPath("Courses")
        XCTAssertEqual(FileTreeRowNaming.newItemPlace(in: rows, folder: courses, isFolder: true).map { [$0.index, $0.depth] }, [1, 1])
        XCTAssertEqual(FileTreeRowNaming.newItemPlace(in: rows, folder: courses, isFolder: false).map { [$0.index, $0.depth] }, [3, 1])
        XCTAssertEqual(FileTreeRowNaming.newItemPlace(in: rows, folder: .root, isFolder: false).map { [$0.index, $0.depth] }, [4, 0])
        XCTAssertEqual(FileTreeRowNaming.newItemPlace(in: rows, folder: .root, isFolder: true).map { [$0.index, $0.depth] }, [0, 0])
        // A folder with no files yet, or not listed yet: the field goes at the end of what it shows.
        XCTAssertEqual(FileTreeRowNaming.newItemPlace(in: rows, folder: try VaultPath("Courses/Labs"), isFolder: false).map { [$0.index, $0.depth] }, [2, 2])
        XCTAssertNil(FileTreeRowNaming.newItemPlace(in: rows, folder: try VaultPath("Elsewhere"), isFolder: false))
    }

    func testNothingIsNamedInARowWhileTheTreeIsNotOnScreen() throws {
        let (workspace, naming) = try makeNaming(rows: [try row("Root.md", depth: 0)])
        naming.isTreeOnScreen = { false }
        XCTAssertFalse(naming.beginNaming(.rename(try VaultPath("Root.md"))))
        XCTAssertNil(naming.field)
        workspace.requestRename(try VaultPath("Root.md"))
        guard case .rename = workspace.fileSheet else { return XCTFail("The Rename sheet stands in.") }
    }

    /// A rename starts with the name the row shows, without a note's extension; Return on a name the folder already
    /// has keeps the field and asks for the keyboard again, and the keyboard's loss of focus that follows is not a
    /// click elsewhere.
    func testReturnOnATakenNameKeepsTheFieldThroughTheFocusItsReturnTakes() throws {
        // The naming holds its workspace weakly, as the list's host does.
        let (workspace, naming) = try makeNaming(rows: [try row("Root.md", depth: 0), try row("Other.md", depth: 0)])
        defer { withExtendedLifetime(workspace) {} }
        XCTAssertTrue(naming.beginNaming(.rename(try VaultPath("Root.md"))))
        XCTAssertEqual(naming.field?.text, "Root")
        naming.setText("other")
        XCTAssertNotNil(naming.problem)
        naming.end(.returnKey)
        XCTAssertNotNil(naming.field)
        XCTAssertEqual(naming.refocusRequest, 1)
        naming.end(.focusLeft)
        XCTAssertNotNil(naming.field, "The focus Return took away is not a click elsewhere.")
        naming.end(.escapeKey)
        XCTAssertNil(naming.field)
    }

    /// A new item in a folded folder opens the folder and the folders above it.
    func testANewItemOpensItsFolderAndTheFoldersAboveIt() throws {
        let (workspace, naming) = try makeNaming(rows: [try row("Signals", depth: 0, isFolder: true)])
        let labs = try VaultPath("Signals/Labs")
        try FileManager.default.createDirectory(at: try labs.url(in: try XCTUnwrap(workspace.folderAccess?.root)), withIntermediateDirectories: true)
        XCTAssertTrue(naming.beginNaming(.create(.note, in: labs)))
        XCTAssertEqual(workspace.expandedFolders, [try VaultPath("Signals"), labs])
        XCTAssertEqual(naming.field?.text, "")
        XCTAssertFalse(naming.beginNaming(.create(.note, in: try VaultPath("Signals/Missing"))), "A folder not there yet has no row.")
    }

    /// The field stayed over a change of vault, and leaving it then made the item in the vault that had opened.
    func testANameBeingTypedIsKeptInItsVaultWhenAnotherOpens() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "TreeRowNaming", files: ["Root.md": "Text."], for: self).root
        let otherVault = try TemporaryVault.make(prefix: "TreeRowNamingOther", files: ["Root.md": "Text."], for: self).root
        try await workspace.openFolderAsVault(vault)
        let naming = workspace.fileTreeContents.rowNaming
        naming.attach(to: workspace.fileTreeRowNamingVault)
        naming.isTreeOnScreen = { true }
        workspace.registerFileTreeNaming(naming)
        XCTAssertTrue(naming.beginNaming(.create(.canvas, in: .root)))
        naming.setText("Plan")

        try await workspace.openFolderAsVault(otherVault)
        XCTAssertNil(naming.field)
        await naming.keepNameBeingTyped()

        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Plan.canvas").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent("Plan.canvas").path))
    }

    private func makeNaming(rows: [FileTreeRow]) throws -> (WorkspaceModel, FileTreeRowNaming) {
        let vault = try TemporaryVault.make(prefix: "TreeRowNaming", for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        var children: [VaultPath: [VaultEntry]] = [:]
        for row in rows { children[row.entry.path.parent, default: []].append(row.entry) }
        workspace.fileTreeContents.apply(rootEntries: children[.root] ?? [], expandedFolders: [])
        let naming = workspace.fileTreeContents.rowNaming
        naming.attach(to: workspace.fileTreeRowNamingVault)
        naming.isTreeOnScreen = { true }
        workspace.registerFileTreeNaming(naming)
        return (workspace, naming)
    }
}
