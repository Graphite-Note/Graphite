/**
 * File: SidebarSearchFollowsChangesMacTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: The results of a search left open in the sidebar follow the vault: a renamed note under its new name, a deleted one gone, an edited one with its lines where they are now.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class SidebarSearchFollowsChangesMacTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
        try await super.tearDown()
    }

    private func openedWorkspace(files: [String: String]) async throws -> (workspace: WorkspaceModel, vault: URL) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "SidebarSearch", files: files, for: self).root.resolvingSymlinksInPath()
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        return (workspace, vault)
    }

    private func showSidebar(of workspace: WorkspaceModel) {
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { sidebar })
        window.showInvisibly()
        self.window = window
    }

    private func resultNames(of workspace: WorkspaceModel) -> [String] { workspace.sidebarSearch.results.map(\.path.rawValue) }

    func testARenamedADeletedAndAnEditedNoteAreShownAsTheyAreNow() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Bread.md": "flour water salt", "Cake.md": "flour sugar", "Soup.md": "leek\n"])
        showSidebar(of: workspace)
        workspace.sidebarSearch.query = "flour"
        try await waitUntil("the search has its results") { self.resultNames(of: workspace) == ["Bread.md", "Cake.md"] }

        await workspace.rename(try VaultPath("Bread.md"), to: "Sourdough")
        try await waitUntil("the renamed note has its new name") { self.resultNames(of: workspace) == ["Cake.md", "Sourdough.md"] }

        await workspace.delete(try VaultPath("Cake.md"))
        try await waitUntil("the deleted note is gone") { self.resultNames(of: workspace) == ["Sourdough.md"] }

        try Data("a line above\nflour water salt".utf8).write(to: vault.appendingPathComponent("Sourdough.md"))
        workspace.refreshIndex(for: [try VaultPath("Sourdough.md")])
        try await waitUntil("the match is where the word is now") { workspace.sidebarSearch.results.first?.matches.first?.location == 13 }
        XCTAssertNil(workspace.errorMessage)
    }

    /// Notes past the first page stay listed when the search runs again, so the list does not jump while someone reads far down in it.
    func testResultsLoadedByScrollingStayListed() async throws {
        var files: [String: String] = [:]
        for number in 100..<180 { files["Note \(number).md"] = "flour" }
        let (workspace, _) = try await openedWorkspace(files: files)
        workspace.sidebarSearch.query = "flour"
        await workspace.search()
        XCTAssertEqual(workspace.sidebarSearch.results.count, 50)
        await workspace.loadMoreSearchResults()
        XCTAssertEqual(workspace.sidebarSearch.results.count, 80)

        await workspace.search(followsChanges: true)

        XCTAssertEqual(Set(resultNames(of: workspace)).count, 80, "Each note once.")
        XCTAssertEqual(workspace.sidebarSearch.results.count, 80)
    }

    /// Folders found stand above the files and do not count as files of the page: each save read one page more.
    func testAFolderAmongTheResultsDoesNotMakeTheListLongerWithEachSave() async throws {
        var files: [String: String] = [:]
        for number in 100..<220 { files["Flour/Note \(number).md"] = "text" }
        let (workspace, _) = try await openedWorkspace(files: files)
        workspace.sidebarSearch.query = "folder:flour"
        await workspace.search()
        let listedCount = workspace.sidebarSearch.results.count
        XCTAssertEqual(workspace.sidebarSearch.results.first?.kind, .folder)
        XCTAssertLessThan(listedCount, 120)

        await workspace.search(followsChanges: true)
        await workspace.search(followsChanges: true)

        XCTAssertEqual(workspace.sidebarSearch.results.count, listedCount)
    }

    /// A change that comes while the search runs is not lost, and a scan's own search is not followed by a second one.
    func testASearchKnowsWhichChangeItTookIn() async throws {
        let (workspace, vault) = try await openedWorkspace(files: ["Bread.md": "flour"])
        workspace.sidebarSearch.query = "flour"
        await workspace.search()
        XCTAssertEqual(workspace.sidebarSearch.searchedIndexVersion, workspace.indexVersion)

        await workspace.indexScanFoundChanges(isAnotherScanQueued: false)
        XCTAssertEqual(workspace.sidebarSearch.searchedIndexVersion, workspace.indexVersion)
        try "flour and yeast".write(to: vault.appendingPathComponent("Bread.md"), atomically: true, encoding: .utf8)
        await workspace.refreshIndexAndRecordChange(for: [try VaultPath("Bread.md")])
        XCTAssertNotEqual(workspace.sidebarSearch.searchedIndexVersion, workspace.indexVersion)
    }

    /// A pattern that takes too long says so once, when it is typed, and not again with every save while the search is open.
    func testASearchThatFailsAgainSaysNothing() async throws {
        let (workspace, _) = try await openedWorkspace(files: ["Letters.md": String(repeating: "a", count: 40) + "!"])
        workspace.sidebarSearch.query = "/(a+)+$/"
        await workspace.search()
        XCTAssertNotNil(workspace.errorMessage)
        workspace.errorMessage = nil

        await workspace.search(followsChanges: true)

        XCTAssertNil(workspace.errorMessage)
    }

    /// Every save while typing changes the index, so a search that takes long in a large vault waits for the typing to end.
    func testASlowSearchWaitsLongerBeforeItRunsAgain() {
        XCTAssertEqual(SearchFollowingChanges.pause(afterSearchLasting: .milliseconds(20)), .milliseconds(300))
        XCTAssertEqual(SearchFollowingChanges.pause(afterSearchLasting: .seconds(2)), .seconds(10))
    }
}
#endif
