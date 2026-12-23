/**
 * File: WorkspaceSettingsReadingTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: What a vault opening shows while one of its settings files is still in iCloud.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

/// A settings file that takes long to read holds up only what it says.
@MainActor
final class WorkspaceSettingsReadingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    func testTheNoteItsFontsAndTheFileListShowWhileTheBookmarksAreStillInICloud() async throws {
        let vault = try testBed.makeVault(files: [
            "Lecture.md": "A lecture.\n",
            ".obsidian/appearance.json": #"{"baseFontSize": 21}"#,
            ".obsidian/app.json": #"{"tabSize": 7}"#,
            ".obsidian/templates.json": #"{"folder": "Models"}"#,
        ])
        let bookmarksFile = try FileThatWaitsToBeRead(at: vault.appendingPathComponent(".obsidian/bookmarks.json"))
        defer { bookmarksFile.stopWaiting() }
        let workspace = try testBed.isolatedDevice().makeWorkspace()

        let opening = Task { @MainActor in try await workspace.openFolderAsVault(vault) }
        try await waitUntil("the file list shows") { workspace.hasListedRoot }
        try await testBed.open("Lecture.md", in: workspace)

        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Lecture.md"])
        XCTAssertEqual(workspace.markdownSession?.text, "A lecture.\n")
        XCTAssertEqual(workspace.vaultAppearance.baseFontSize, 21)
        XCTAssertEqual(workspace.vaultSettings.tabSize, 7)
        try await waitUntil("the other settings are read") { workspace.templateSettings.folder == "Models" }
        bookmarksFile.stopWaiting()
        try await opening.value
    }
}
