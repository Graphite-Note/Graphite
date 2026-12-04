import GraphiteTestSupport
import XCTest
@testable import GraphiteCore

final class NavigationTests: XCTestCase {
    func testFuzzyMatchingPrefersWordStartsAndRuns() throws {
        XCTAssertNil(FuzzyMatcher.match("xyz", in: "Lecture notes"))
        let wordStarts = try XCTUnwrap(FuzzyMatcher.match("ln", in: "Lecture notes"))
        let scattered = try XCTUnwrap(FuzzyMatcher.match("ln", in: "Balance sheet"))
        XCTAssertGreaterThan(wordStarts.score, scattered.score)
        XCTAssertEqual(wordStarts.matchedRanges, [0..<1, 8..<9])
        let prefix = try XCTUnwrap(FuzzyMatcher.match("lec", in: "Lecture 3"))
        let inside = try XCTUnwrap(FuzzyMatcher.match("lec", in: "Collection of lectures"))
        XCTAssertGreaterThan(prefix.score, inside.score)
        XCTAssertNotNil(FuzzyMatcher.match("ubung", in: "Übungsblatt 2"), "Accents are ignored.")
        XCTAssertEqual(FuzzyMatcher.match("💡i", in: "💡 Ideas")?.matchedRanges, [0..<2, 3..<4])
    }

    func testHistoryGoesBackAndForwardLikeABrowser() throws {
        var history = NavigationHistory()
        let first = try VaultPath("A.md"), second = try VaultPath("B.md"), third = try VaultPath("C.md")
        history.visit(first); history.visit(second); history.visit(third)
        XCTAssertEqual(history.goBack(), second)
        XCTAssertEqual(history.goBack(), first)
        XCTAssertFalse(history.canGoBack)
        XCTAssertEqual(history.goForward(), second)
        history.visit(try VaultPath("D.md"))
        XCTAssertFalse(history.canGoForward, "Visiting drops what was ahead.")
        XCTAssertEqual(history.entries.map(\.name), ["A.md", "B.md", "D.md"])
        history.replacePrefix(second, with: try VaultPath("Folder/B2.md"))
        XCTAssertEqual(history.entries.map(\.rawValue), ["A.md", "Folder/B2.md", "D.md"])
        history.remove(inside: try VaultPath("D.md"))
        XCTAssertEqual(history.current?.rawValue, "Folder/B2.md")
        history.visit(first)
        history.remove(inside: try VaultPath("Folder"))
        XCTAssertEqual(history.entries.map(\.name), ["A.md"], "A.md, then A.md again once B2 is gone, is one step.")
    }

    func testHistoryListsEntriesEachWayAndJumpsSeveralStepsAtOnce() throws {
        var history = NavigationHistory()
        XCTAssertTrue(history.backEntries(limit: 5).isEmpty)
        XCTAssertNil(history.move(steps: -1))
        for name in ["A.md", "B.md", "C.md", "D.md"] { history.visit(try VaultPath(name)) }
        XCTAssertEqual(history.backEntries(limit: 5).map(\.steps), [-1, -2, -3])
        XCTAssertEqual(history.backEntries(limit: 5).map(\.path.name), ["C.md", "B.md", "A.md"], "The nearest first, as Safari's back menu.")
        XCTAssertEqual(history.backEntries(limit: 2).map(\.path.name), ["C.md", "B.md"])
        XCTAssertTrue(history.forwardEntries(limit: 5).isEmpty)
        XCTAssertEqual(history.move(steps: -3)?.name, "A.md")
        XCTAssertEqual(history.current?.name, "A.md")
        XCTAssertEqual(history.forwardEntries(limit: 5).map(\.path.name), ["B.md", "C.md", "D.md"])
        XCTAssertEqual(history.forwardEntries(limit: 5).map(\.steps), [1, 2, 3])
        XCTAssertNil(history.move(steps: 4), "Past the end does not move.")
        XCTAssertNil(history.move(steps: 0))
        XCTAssertEqual(history.current?.name, "A.md")
        XCTAssertEqual(history.entry(steps: 2)?.name, "C.md")
        XCTAssertEqual(history.move(steps: 2)?.name, "C.md")
        XCTAssertTrue(history.canGoBack && history.canGoForward)
    }

    func testRemovalsAndTrimmingKeepTheDocumentShown() throws {
        var history = NavigationHistory()
        for name in ["A.md", "B.md", "C.md", "D.md"] { history.visit(try VaultPath(name)) }
        _ = history.move(steps: -1) // C
        history.remove(inside: try VaultPath("A.md"))
        XCTAssertEqual(history.current?.name, "C.md", "An entry before it goes: C stays the document shown.")
        XCTAssertEqual(history.entry(steps: -1)?.name, "B.md")
        history.remove(inside: try VaultPath("C.md"))
        XCTAssertEqual(history.current?.name, "B.md", "C goes: the one before it becomes current.")
        XCTAssertEqual(history.entries.map(\.name), ["B.md", "D.md"])
        for index in 0..<NavigationHistory.maximumEntryCount { history.visit(try VaultPath("Note \(index).md")) }
        XCTAssertEqual(history.entries.count, NavigationHistory.maximumEntryCount, "The oldest entries are dropped beyond the maximum.")
        XCTAssertEqual(history.current?.name, "Note \(NavigationHistory.maximumEntryCount - 1).md")
    }

    func testRecentFilesKeepNewestFirstWithoutRepeats() throws {
        var recent = RecentFiles()
        for name in ["A.md", "B.md", "A.md"] { recent.record(try VaultPath(name)) }
        XCTAssertEqual(recent.paths.map(\.name), ["A.md", "B.md"])
        recent.replacePrefix(try VaultPath("B.md"), with: try VaultPath("A.md"))
        XCTAssertEqual(recent.paths.map(\.name), ["A.md"])
    }
}
