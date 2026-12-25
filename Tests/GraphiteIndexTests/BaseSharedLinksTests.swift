/**
 * File: BaseSharedLinksTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The names and links the bases of a vault share: loaded once for all of them, never stale after a save, a
 *              rename, a move, a new note, a deletion or an emptied index, and let go once no base asks.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class BaseSharedLinksTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "BaseSharedLinksVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        try write("Target.\n", to: "Target.md")
        for number in 0..<12 { try write("See [[Target]].\n", to: "Linking \(number).md") }
        _ = try await index.reconcile(root: vault)
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.appendingPathExtension("cache")) // A temporary folder.
    }

    private func write(_ text: String, to path: String) throws {
        let location = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: location)
    }

    private func refresh(_ paths: String...) async throws {
        try await index.refresh(paths: try paths.map { path in try VaultPath(path) }, root: vault)
    }

    /// The notes linking to `path` as a run of a base that already asked about many links answers.
    private func backlinksFromMemory(to path: String) throws -> [String] {
        let provider = index.baseRecordProvider
        let target = try VaultPath(path)
        for _ in 0..<BaseIndexRecordProvider.lookupsBeforeLoadingLinks { _ = provider.backlinks(to: target) }
        let backlinks = provider.backlinks(to: target)
        try provider.throwIfLookupFailed()
        XCTAssertEqual(backlinks, provider.backlinks(to: target))
        // The database's own answer, one read a link, is what memory must agree with.
        let fromDatabase = BaseIndexRecordProvider(databasePool: index.databasePool, lookupsBeforeLoadingLinks: .max)
        XCTAssertEqual(backlinks, fromDatabase.backlinks(to: target), path)
        return backlinks.map(\.rawValue)
    }

    func testTheRunsOfSeveralBasesLoadTheNamesAndLinksOnce() async throws {
        let index = try XCTUnwrap(index)
        let target = try VaultPath("Target.md")
        let answers = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<14 {
                group.addTask {
                    let provider = index.baseRecordProvider
                    var count = 0
                    for _ in 0..<20 { count = provider.backlinks(to: target).count }
                    return count
                }
            }
            var answers: [Int] = []
            for await answer in group { answers.append(answer) }
            return answers
        }
        XCTAssertEqual(answers, Array(repeating: 12, count: 14))
        XCTAssertEqual(index.baseSharedLinks.loadCount, 1, "Was one load a base.")
    }

    func testASaveThatChangesNoLinkKeepsThemAndOneThatDoesLoadsThemAgain() async throws {
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        try write("---\nstatus: done\n---\nSee [[Target]], again, with more words.\n", to: "Linking 3.md")
        try await refresh("Linking 3.md")
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        XCTAssertEqual(index.baseSharedLinks.loadCount, 1, "Text and a property that links nothing change no link.")

        try write("No link any more.\n", to: "Linking 3.md")
        try await refresh("Linking 3.md")
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 11)
        try write("---\nabout: \"[[Target]]\"\n---\nA link in a property.\n", to: "Linking 3.md")
        try await refresh("Linking 3.md")
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        XCTAssertEqual(index.baseSharedLinks.loadCount, 3)
    }

    func testNewRenamedMovedAndDeletedNotesAreInTheNextRun() async throws {
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        try write("Also [[Target]].\n", to: "New.md")
        try await refresh("New.md")
        XCTAssertTrue(try backlinksFromMemory(to: "Target.md").contains("New.md"))

        try FileManager.default.removeItem(at: vault.appendingPathComponent("New.md"))
        try await refresh("New.md")
        XCTAssertFalse(try backlinksFromMemory(to: "Target.md").contains("New.md"))

        // The target takes another name, then moves: the links written with the old name reach nothing, then reach it again.
        let target = vault.appendingPathComponent("Target.md")
        try FileManager.default.moveItem(at: target, to: vault.appendingPathComponent("Renamed.md"))
        try await refresh("Target.md", "Renamed.md")
        XCTAssertEqual(try backlinksFromMemory(to: "Renamed.md"), [])
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Renamed.md"), to: vault.appendingPathComponent("Folder/Target.md"))
        try await refresh("Renamed.md", "Folder/Target.md")
        XCTAssertEqual(try backlinksFromMemory(to: "Folder/Target.md").count, 12)
    }

    func testAnAliasGivenToANoteIsInTheNextRun() async throws {
        try write("See [[Aim]].\n", to: "By alias.md")
        try await refresh("By alias.md")
        XCTAssertFalse(try backlinksFromMemory(to: "Target.md").contains("By alias.md"))
        try write("---\naliases: [Aim]\n---\nTarget.\n", to: "Target.md")
        try await refresh("Target.md")
        XCTAssertTrue(try backlinksFromMemory(to: "Target.md").contains("By alias.md"))
    }

    func testAScanAndAnEmptiedIndexAreInTheNextRun() async throws {
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        try write("Also [[Target]].\n", to: "Found by the scan.md")
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Linking 0.md"))
        _ = try await index.reconcile(root: vault)
        let afterTheScan = try backlinksFromMemory(to: "Target.md")
        XCTAssertTrue(afterTheScan.contains("Found by the scan.md"))
        XCTAssertFalse(afterTheScan.contains("Linking 0.md"))

        try await index.removeAllEntries()
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md"), [])
        _ = try await index.reconcile(root: vault)
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md"), afterTheScan)
    }

    func testAnUnchangedVaultAndASettingsFileLeaveThemLoaded() async throws {
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        _ = try await index.reconcile(root: vault)
        try await refresh(".obsidian/workspace.json")
        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        XCTAssertEqual(index.baseSharedLinks.loadCount, 1)
    }

    /// A gallery finds the picture of each card by its name: the ninth one loaded the links of the whole vault.
    func testABaseThatOnlyFollowsLinksLoadsNoLinks() async throws {
        let source = try VaultPath("Linking 0.md")
        let provider = index.baseRecordProvider
        for number in 0..<100 {
            XCTAssertEqual(provider.resolveLinkTarget("Linking \(number % 12)", from: source, isWiki: true), try VaultPath("Linking \(number % 12).md"))
        }
        XCTAssertEqual(index.baseSharedLinks.loadCount, 0, "A hundred names are asked of the index.")

        for _ in 0..<BaseIndexRecordProvider.lookupsBeforeLoadingNames { _ = provider.resolveLinkTarget("Target", from: source, isWiki: true) }
        XCTAssertEqual(provider.resolveLinkTarget("Target", from: source, isWiki: true), try VaultPath("Target.md"))
        XCTAssertEqual(index.baseSharedLinks.loadCount, 1, "Thousands are answered from memory.")
        XCTAssertEqual(index.baseSharedLinks.linksLoadCount, 0, "By the names alone.")

        XCTAssertEqual(try backlinksFromMemory(to: "Target.md").count, 12)
        XCTAssertEqual(index.baseSharedLinks.loadCount, 1, "The links are resolved by the names loaded before.")
        XCTAssertEqual(index.baseSharedLinks.linksLoadCount, 1)
        try provider.throwIfLookupFailed()
    }

    func testTheyGoOnceNoBaseAsks() async throws {
        let sharedLinks = BaseSharedLinks(keepingTime: .milliseconds(50))
        let provider = BaseIndexRecordProvider(databasePool: index.databasePool, sharedLinks: sharedLinks, lookupsBeforeLoadingLinks: 0)
        XCTAssertEqual(provider.backlinks(to: try VaultPath("Target.md")).count, 12)
        XCTAssertTrue(sharedLinks.isHoldingLinks)
        try await waitUntil("the names and links go") { !sharedLinks.isHoldingLinks }
        XCTAssertEqual(provider.backlinks(to: try VaultPath("Target.md")).count, 12, "The run that took them keeps them to its end.")
    }
}
