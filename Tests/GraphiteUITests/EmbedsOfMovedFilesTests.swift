/**
 * File: EmbedsOfMovedFilesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The embeds of an open note look their files up again after Graphite moved or deleted one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// `![[photo.png]]` stays as it is when the picture moves to another folder, so nothing in the note says that its file is
/// elsewhere. The vault's monitor is stopped here: the Mac tells it of Graphite's own moves a second or two later, the iPad
/// and the iPhone never do.
@MainActor
final class EmbedsOfMovedFilesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func workspaceShowingAPicture() async throws -> WorkspaceModel {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Note.md": "![[photo.png]]\n", "Inbox/photo.png": "picture", "Pictures/Other.md": ""])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        workspace.vaultSettings.updatesLinksAutomatically = true
        try await testBed.open("Note.md", in: workspace)
        for presenter in NSFileCoordinator.filePresenters where presenter.presentedItemURL.map(WorkspaceModel.comparablePath(of:)) == WorkspaceModel.comparablePath(of: vault) {
            NSFileCoordinator.removeFilePresenter(presenter)
        }
        return workspace
    }

    func testAPictureMovedToAnotherFolderIsLookedUpAgain() async throws {
        let workspace = try await workspaceShowingAPicture()
        let newPath = try VaultPath("Pictures/photo.png")
        let versionBefore = workspace.fileVersion(of: newPath)

        await workspace.move(try VaultPath("Inbox/photo.png"), to: newPath)

        XCTAssertNil(workspace.errorMessage)
        try await waitUntil("the picture's embeds are drawn again") { workspace.fileVersion(of: newPath) > versionBefore }
        let found = try await workspace.index?.resolve("photo.png", from: try VaultPath("Note.md"), isWiki: true)
        XCTAssertEqual(found, [newPath], "The lookup finds the new place.")
        XCTAssertEqual(workspace.markdownSession?.text, "![[photo.png]]\n")
    }

    func testADeletedPictureIsLookedUpAgain() async throws {
        let workspace = try await workspaceShowingAPicture()
        workspace.vaultSettings.deletionMethod = .vaultTrash
        let path = try VaultPath("Inbox/photo.png")
        let versionBefore = workspace.fileVersion(of: path)

        await workspace.delete(path)

        try await waitUntil("the picture's embeds are drawn again") { workspace.fileVersion(of: path) > versionBefore }
        let found = try await workspace.index?.resolve("photo.png", from: try VaultPath("Note.md"), isWiki: true)
        XCTAssertEqual(found, [], "The lookup finds nothing.")
    }
}
