/**
 * File: MoveToFolderTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: Move to… shows the vault's folders as a tree of names opened at the item's own folder, with the folders
 *              moved into lately first and New Folder moving the item into the folder it makes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Asked for 2026-12-11: "moving files around to other folders in the vault is not easy nor is smooth".
@MainActor
final class MoveToFolderTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private let vaultFolders = ["Archive", "Archive/2024", "Archive/2025", "Archive/2025/Autumn", "Archive/2025/Spring",
                                "Courses", "Courses/Signals", "Courses/Signals/Lectures", "Inbox", "Projects"]

    private func tree(moving movedPaths: [String]) throws -> MoveDestinationTree {
        MoveDestinationTree(folders: try vaultFolders.map(VaultPath.init), moving: try movedPaths.map(VaultPath.init))
    }

    private func names(_ rows: [MoveDestinationTree.Row]) -> [String] {
        rows.map { row in String(repeating: "  ", count: row.depth) + row.folder.name }
    }

    // MARK: The tree

    func testTheTreeShowsTopLevelNamesAndTheFoldersInsideAnOpenedFolderOneLevelDeeper() throws {
        let tree = try tree(moving: ["Welcome.md"])
        XCTAssertEqual(names(tree.rows(opened: [])), ["Archive", "Courses", "Inbox", "Projects"], "Names, not paths")
        XCTAssertEqual(names(tree.rows(opened: [try VaultPath("Archive"), try VaultPath("Archive/2025")])),
                       ["Archive", "  2024", "  2025", "    Autumn", "    Spring", "Courses", "Inbox", "Projects"])
        XCTAssertEqual(names(tree.rows(opened: [try VaultPath("Archive/2025")])), ["Archive", "Courses", "Inbox", "Projects"],
                       "A folder inside a folded one stays hidden")
        let rows = tree.rows(opened: [])
        XCTAssertEqual(rows.filter(\.hasFolderInside).map(\.folder.name), ["Archive", "Courses"], "Only folders with folders inside get a chevron")
    }

    func testTheSheetOpensAtTheItemsFolderAndMarksIt() throws {
        let tree = try tree(moving: ["Courses/Signals/Lectures/Lecture 1.md"])
        XCTAssertEqual(tree.currentFolder, try VaultPath("Courses/Signals/Lectures"))
        XCTAssertEqual(tree.initiallyOpened, [try VaultPath("Courses"), try VaultPath("Courses/Signals"), try VaultPath("Courses/Signals/Lectures")])
        XCTAssertEqual(names(tree.rows(opened: tree.initiallyOpened)),
                       ["Archive", "Courses", "  Signals", "    Lectures", "Inbox", "Projects"], "The item's folder is in sight")
        XCTAssertTrue(tree.isCurrent(try VaultPath("Courses/Signals/Lectures")))
        XCTAssertFalse(tree.isCurrent(try VaultPath("Courses/Signals")))

        let atTheTop = try self.tree(moving: ["Welcome.md"])
        XCTAssertEqual(atTheTop.currentFolder, .root)
        XCTAssertTrue(atTheTop.isCurrent(.root))
        XCTAssertEqual(atTheTop.initiallyOpened, [], "Nothing to open for an item at the vault's top level")

        let apart = try self.tree(moving: ["Inbox/A.md", "Projects/B.md"])
        XCTAssertNil(apart.currentFolder, "Items in different folders have no one folder")
        XCTAssertFalse(apart.isCurrent(try VaultPath("Inbox")), "Moving into Inbox still moves B")
    }

    func testAFolderBeingMovedAndTheFoldersInsideItAreNotOffered() throws {
        let tree = try tree(moving: ["Archive/2025"])
        XCTAssertFalse(tree.destinations.contains(try VaultPath("Archive/2025")))
        XCTAssertFalse(tree.destinations.contains(try VaultPath("Archive/2025/Spring")))
        XCTAssertTrue(tree.destinations.contains(try VaultPath("Archive")))
        XCTAssertEqual(names(tree.rows(opened: tree.initiallyOpened)), ["Archive", "  2024", "Courses", "Inbox", "Projects"])
    }

    func testSearchFindsFoldersByAnyPartOfTheirPath() throws {
        let tree = try tree(moving: ["Welcome.md"])
        XCTAssertEqual(tree.matches("sig", limit: 10).map(\.rawValue), ["Courses/Signals", "Courses/Signals/Lectures"])
        XCTAssertEqual(tree.matches("2025", limit: 2).count, 2, "At most the limit")
    }

    func testRecentKeepsFoldersThatStillExistAndAreNotWhereTheItemIs() throws {
        let tree = try tree(moving: ["Inbox/Note.md"])
        let ranked = [try VaultPath("Inbox"), try VaultPath("Gone"), try VaultPath("Projects"), try VaultPath("Archive/2024"),
                      try VaultPath("Courses"), try VaultPath("Archive")]
        XCTAssertEqual(tree.recent(from: ranked).map(\.rawValue), ["Projects", "Archive/2024", "Courses"])
    }

    // MARK: The workspace

    func testTheFoldersMovedIntoMostComeFirstAndOnlyThoseMovedInto() async throws {
        let workspace = try await openedWorkspace()
        let folders = try vaultFolders.map(VaultPath.init)
        XCTAssertEqual(workspace.rankedMoveDestinations(among: folders, at: .now), [], "Nothing moved yet")
        workspace.recordMoveDestination(try VaultPath("Inbox"))
        workspace.recordMoveDestination(try VaultPath("Projects"))
        workspace.recordMoveDestination(try VaultPath("Projects"))
        XCTAssertEqual(workspace.rankedMoveDestinations(among: folders, at: .now).map(\.rawValue), ["Projects", "Inbox"])
    }

    func testNewFolderMakesTheFolderAndMovesTheItemsIntoItWithOneUndo() async throws {
        let workspace = try await openedWorkspace()
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        await workspace.move([try VaultPath("Inbox/A.md"), try VaultPath("Inbox/B.md")], intoNewFolderNamed: " Garden ", in: try VaultPath("Projects"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("Projects/Garden/A.md", in: vault))
        XCTAssertTrue(exists("Projects/Garden/B.md", in: vault))
        XCTAssertEqual(workspace.rankedMoveDestinations(among: [try VaultPath("Projects/Garden")], at: .now).map(\.rawValue), ["Projects/Garden"],
                       "The new folder comes first next time")

        await workspace.undoLastFileAction()
        XCTAssertTrue(exists("Inbox/A.md", in: vault))
        XCTAssertTrue(exists("Inbox/B.md", in: vault))

        await workspace.move([try VaultPath("Inbox/A.md")], intoNewFolderNamed: "Garden", in: try VaultPath("Projects"))
        XCTAssertNotNil(workspace.errorMessage, "A name the folder already holds is reported")
        XCTAssertTrue(exists("Inbox/A.md", in: vault), "and nothing moves")
    }

    // MARK: Helpers

    private func openedWorkspace() async throws -> WorkspaceModel {
        let vault = try testBed.makeVault(files: ["Inbox/A.md": "a", "Inbox/B.md": "b", "Projects/Plan.md": "p", "Welcome.md": "w"])
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        return workspace
    }

    private func exists(_ relativePath: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(relativePath).path)
    }
}
