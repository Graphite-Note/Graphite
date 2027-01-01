/**
 * File: CommunityPluginMatchesTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: What the browser of community plugins lists for a search: both lists searched, a plugin of Graphite's own list
 *              not listed again under Obsidian's, and no more rows than the browser shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class CommunityPluginMatchesTests: XCTestCase {
    private func entry(_ identifier: String, name: String) -> CommunityPluginDirectoryEntry {
        CommunityPluginDirectoryEntry(id: identifier, name: name, author: "Someone", description: "Does something", repo: "someone/\(identifier)")
    }

    func testBothListsAreSearchedAndAPluginIsListedOnce() async {
        let graphiteEntries = [entry("tasks", name: "Tasks"), entry("calendar", name: "Calendar")]
        let entries = [entry("other-tasks", name: "My Tasks"), entry("tasks", name: "Tasks"), entry("maps", name: "Maps")]
        let found = await CommunityPluginMatches.search(graphiteEntries: graphiteEntries, entries: entries, for: "task")
        XCTAssertEqual(found.graphiteEntries.map(\.id), ["tasks"])
        XCTAssertEqual(found.entries.map(\.id), ["other-tasks"])

        let everything = await CommunityPluginMatches.search(graphiteEntries: graphiteEntries, entries: entries, for: "")
        XCTAssertEqual(everything.graphiteEntries.map(\.id), ["tasks", "calendar"])
        XCTAssertEqual(everything.entries.map(\.id), ["other-tasks", "maps"])
    }

    func testALongListIsCutToTheRowsTheBrowserShows() async {
        let entries = (0..<1_000).map { number in entry("plugin-\(number)", name: "Plugin \(number)") }
        let found = await CommunityPluginMatches.search(graphiteEntries: [entries[0]], entries: entries, for: "plugin")
        XCTAssertEqual(found.entries.map(\.id), (1...CommunityPluginMatches.maximumEntryCount).map { number in "plugin-\(number)" })
    }
}
