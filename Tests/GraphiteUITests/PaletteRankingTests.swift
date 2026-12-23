/**
 * File: PaletteRankingTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: How the quick switcher and the command palette rank by use, how the phone's list reverses its sections, which
 *              headings it lists, the phone's names for commands, and where each vault's use is kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class PaletteRankingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private func match(_ path: String, score: Double, tier: Int = 0) throws -> QuickSwitcherMatch {
        QuickSwitcherMatch(path: try VaultPath(path), alias: nil, score: score, tier: tier, matchedRanges: [])
    }

    private func command(_ identifier: String, _ title: String) -> PaletteCommand {
        PaletteCommand(id: identifier, title: title, systemImage: "circle") {}
    }

    // MARK: Files

    func testAFileOpenedOftenOutranksAnEqualMatchAndTheTierStillComesFirst() throws {
        var frecency = Frecency()
        for _ in 0..<5 { frecency.record("Often.md", at: now) }
        let ranked = PaletteRanking.rankedFileMatches([try match("Rare.md", score: 10), try match("Often.md", score: 10), try match("Picture.png", score: 40, tier: 1)],
                                                      path: \.path, tier: \.tier, score: \.score, recentPaths: [], frecency: frecency, at: now)
        XCTAssertEqual(ranked.map(\.path.rawValue), ["Often.md", "Rare.md", "Picture.png"])
    }

    func testUseNeverMakesAPoorMatchBeatAGoodOne() throws {
        var frecency = Frecency()
        for _ in 0..<500 { frecency.record("Poor.md", at: now) }
        let ranked = PaletteRanking.rankedFileMatches([try match("Poor.md", score: 4), try match("Good.md", score: 14)], path: \.path, tier: \.tier, score: \.score, recentPaths: [], frecency: frecency, at: now)
        XCTAssertEqual(ranked.first?.path.rawValue, "Good.md")
    }

    func testMatchesThatRankTheSameKeepTheirOrderAndTheRecentOnesGetTheirOldBoost() throws {
        let matches = [try match("A.md", score: 8), try match("B.md", score: 8), try match("C.md", score: 7)]
        XCTAssertEqual(PaletteRanking.rankedFileMatches(matches, path: \.path, tier: \.tier, score: \.score, recentPaths: [], frecency: Frecency(), at: now).map(\.path.rawValue), ["A.md", "B.md", "C.md"])
        XCTAssertEqual(PaletteRanking.rankedFileMatches(matches, path: \.path, tier: \.tier, score: \.score, recentPaths: [try VaultPath("C.md")], frecency: Frecency(), at: now).map(\.path.rawValue),
                       ["C.md", "A.md", "B.md"])
    }

    // MARK: Commands

    func testWithNothingTypedTheCommandsUsedMostLeadThenTheOlderRecentsThenTheRest() {
        let commands = [command("a", "Alpha"), command("b", "Bravo"), command("c", "Charlie"), command("d", "Delta")]
        var frecency = Frecency()
        frecency.record("d", at: now); frecency.record("d", at: now); frecency.record("c", at: now)
        let ordered = PaletteRanking.orderedCommands(commands, matching: "", legacyRecentIdentifiers: ["b"], frecency: frecency, at: now)
        XCTAssertEqual(ordered.map(\.command.id), ["d", "c", "b", "a"])
    }

    func testTypedLettersRankByMatchWithUseBreakingCloseCalls() {
        let commands = [command("a", "Open settings"), command("b", "Open search"), command("c", "Toggle sidebar")]
        let plain = PaletteRanking.orderedCommands(commands, matching: "open se", legacyRecentIdentifiers: [], frecency: Frecency(), at: now)
        XCTAssertEqual(Set(plain.map(\.command.id)), ["a", "b"])
        var frecency = Frecency()
        for _ in 0..<3 { frecency.record("b", at: now) }
        let used = PaletteRanking.orderedCommands(commands, matching: "open se", legacyRecentIdentifiers: [], frecency: frecency, at: now)
        XCTAssertEqual(used.first?.command.id, "b")
        XCTAssertNotNil(used.first?.match)
    }

    func testRunningACommandFromTheListCountsItsUseAndRemembersItAsRecent() throws {
        var recent: [String] = []
        var counted: [String] = []
        let binding = Binding(get: { recent }, set: { recent = $0 })
        let items = CommandPaletteItems.items(for: [command("a", "Alpha")], matching: "", recentCommandIdentifiers: binding, now: now, didRun: { counted.append($0) })
        try XCTUnwrap(items.first).run()
        XCTAssertEqual(counted, ["a"])
        XCTAssertEqual(recent, ["a"])
    }

    // MARK: The phone's list

    func testASectionHeadingIsAboveItsFirstRowFromTheTopAndAboveItsLastRowWhenDrawnFromTheBottom() {
        let titles: [String?] = ["Quick", "Quick", "Pinned and Recent", "Pinned and Recent", "Pinned and Recent"]
        XCTAssertEqual(PaletteSections.headings(for: titles, isReversed: false), ["Quick", nil, "Pinned and Recent", nil, nil])
        XCTAssertEqual(PaletteSections.headings(for: titles, isReversed: true), [nil, "Quick", nil, nil, "Pinned and Recent"])
        XCTAssertEqual(PaletteSections.headings(for: [nil, nil, "Headings"], isReversed: true), [nil, nil, "Headings"])
    }

    func testHeadingsListedAreFewAndNeverOnlyTheirNoteName() throws {
        func heading(_ path: String, _ text: String) throws -> QuickSwitcherHeadingMatch {
            QuickSwitcherHeadingMatch(path: try VaultPath(path), heading: text, score: 0, matchedRanges: [])
        }
        let found = [try heading("Trip.md", "Trip"), try heading("Trip.md", "Packing list"), try heading("Trip.md", "Packing for kids"), try heading("Trip.md", "Packing more"),
                     try heading("Work.md", "Packing"), try heading("A.md", "Pack one"), try heading("B.md", "Pack two"), try heading("C.md", "Pack three")]
        let selected = QuickSwitcherHeadingRows.selected(from: found)
        XCTAssertEqual(selected.map(\.heading), ["Packing list", "Packing for kids", "Packing", "Pack one", "Pack two"])
    }

    func testAHeadingAHoldsTwiceIsListedOnceSoRowIdentifiersStayUnique() throws {
        func heading(_ path: String, _ text: String) throws -> QuickSwitcherHeadingMatch {
            QuickSwitcherHeadingMatch(path: try VaultPath(path), heading: text, score: 0, matchedRanges: [])
        }
        let found = [try heading("Trip.md", "Notes"), try heading("Trip.md", "Notes"), try heading("Trip.md", "Notes again"), try heading("Work.md", "Notes")]
        let selected = QuickSwitcherHeadingRows.selected(from: found)
        XCTAssertEqual(selected.map(\.id), ["Trip.md#Notes", "Trip.md#Notes again", "Work.md#Notes"])
        XCTAssertEqual(Set(selected.map(\.id)).count, selected.count)
    }

    // MARK: Words

    func testThePhoneNamesCommandsInPlainWordsWithoutPrefixesOrSidebars() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "# Note\n\nText.\n"])
        await workspace.open(try VaultPath("Note.md"))
        let actions = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {}, showSidebar: {},
                                    showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {})
        let commands = WorkspaceCommandList.phoneCommands(WorkspaceCommandList.commands(for: workspace, window: actions, offersSplit: false))
        XCTAssertGreaterThan(commands.count, 20)
        for command in commands {
            let lowercasedTitle = command.title.lowercased()
            for avoided in ["sidebar", "quick switcher", "current file", "obsidian", "files:", "bookmarks:", "search:", "workspace:", "toggle left"] {
                XCTAssertFalse(lowercasedTitle.contains(avoided), "“\(command.title)” (\(command.id)) holds “\(avoided)”.")
            }
        }
        for command in commands where !command.id.hasPrefix("community-plugin") {
            XCTAssertFalse(command.title.contains(": "), "“\(command.title)” (\(command.id)) keeps an Obsidian prefix.")
        }
        XCTAssertFalse(commands.contains { command in command.id == "switcher" })
        XCTAssertEqual(commands.first { command in command.id == "new-note" }?.title, "New Note")
        XCTAssertEqual(commands.first { command in command.id == "reveal" }?.title, "Show in File List")
    }

    func testTwoCommandsThatChangeWithTheNoteAreNamedByTheirState() {
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "pin-tab", currently: "Pin current tab"), "Pin Tab")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "pin-tab", currently: "Unpin current tab"), "Unpin Tab")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "bookmarks-file", currently: "Bookmarks: Remove bookmark"), "Remove Bookmark")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "bookmarks-file", currently: "Bookmarks: Bookmark current file"), "Bookmark This Note")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "heading-3", currently: "Set as heading 3"), "Heading 3")
        XCTAssertNil(PhoneCommandWording.title(forCommand: "community-plugin:x", currently: "Plugin: Do it"), "A plugin's own command keeps its name.")
    }

    // MARK: Where the use is kept

    /// A renamed folder keeps its place under Move to…'s Recent, and a renamed note keeps its place among the link suggestions.
    func testARenamedFolderStaysAmongTheRecentMoveDestinationsAndANoteAmongTheSuggestions() throws {
        let store = VaultUsageStore(defaults: try IsolatedWorkspaceDevice.make(for: self).defaults)
        let vault = UUID(), now = Date.now
        store.record("Courses/Signals", in: .moveDestinations, forVault: vault, at: now)
        store.record(SuggestionRanking.linkKey("Courses/Signals/Week 1.md"), in: .suggestions, forVault: vault, at: now)
        store.record(SuggestionRanking.tagKey("Courses"), in: .suggestions, forVault: vault, at: now)

        store.renameFile("Courses", to: "Lectures", forVault: vault)
        XCTAssertGreaterThan(store.frecency(.moveDestinations, forVault: vault).score(of: "Lectures/Signals", at: now), 0)
        XCTAssertEqual(store.frecency(.moveDestinations, forVault: vault).score(of: "Courses/Signals", at: now), 0)
        XCTAssertGreaterThan(store.frecency(.suggestions, forVault: vault).score(of: SuggestionRanking.linkKey("Lectures/Signals/Week 1.md"), at: now), 0)
        XCTAssertGreaterThan(store.frecency(.suggestions, forVault: vault).score(of: SuggestionRanking.tagKey("Courses"), at: now), 0, "A tag of the folder's name is no folder.")

        store.removeFile("Lectures", forVault: vault)
        XCTAssertEqual(store.frecency(.moveDestinations, forVault: vault).score(of: "Lectures/Signals", at: now), 0)
    }

    func testEachVaultKeepsItsOwnUseAndSearchesOnTheDeviceAndForgetsThemWithTheVault() throws {
        let suite = "VaultUsageStoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vaultA = UUID(), vaultB = UUID()
        let store = VaultUsageStore(defaults: defaults)
        store.record("Plan.md", in: .files, forVault: vaultA, at: now)
        store.record("new-note", in: .commands, forVault: vaultA, at: now)
        var searches = RecentSearches()
        searches.record("budget")
        store.updateRecentSearches(searches, forVault: vaultA)

        let reopened = VaultUsageStore(defaults: defaults)
        XCTAssertEqual(reopened.frecency(.files, forVault: vaultA).score(of: "Plan.md", at: now), 1, accuracy: 1e-9)
        XCTAssertEqual(reopened.frecency(.commands, forVault: vaultA).score(of: "new-note", at: now), 1, accuracy: 1e-9)
        XCTAssertEqual(reopened.recentSearches(forVault: vaultA).queries, ["budget"])
        XCTAssertTrue(reopened.frecency(.files, forVault: vaultB).isEmpty)
        XCTAssertTrue(reopened.recentSearches(forVault: vaultB).queries.isEmpty)

        reopened.renameFile("Plan.md", to: "Plans/Plan.md", forVault: vaultA)
        XCTAssertEqual(reopened.frecency(.files, forVault: vaultA).score(of: "Plans/Plan.md", at: now), 1, accuracy: 1e-9)
        reopened.forgetVault(vaultA)
        XCTAssertTrue(VaultUsageStore(defaults: defaults).frecency(.files, forVault: vaultA).isEmpty)
        XCTAssertTrue(VaultUsageStore(defaults: defaults).recentSearches(forVault: vaultA).queries.isEmpty)
    }

    func testOpeningANoteCountsItForTheVaultAndFollowsItsRename() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Plan.md": "# Plan\n"])
        await workspace.open(try VaultPath("Plan.md"))
        XCTAssertGreaterThan(workspace.fileFrecency.score(of: "Plan.md", at: .now), 0.9)
        workspace.followMoveInNavigation(from: try VaultPath("Plan.md"), to: try VaultPath("Plans/Plan.md"))
        XCTAssertEqual(workspace.fileFrecency.score(of: "Plan.md", at: .now), 0)
        XCTAssertGreaterThan(workspace.fileFrecency.score(of: "Plans/Plan.md", at: .now), 0.9)
    }
}
