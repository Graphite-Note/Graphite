/**
 * File: FrecencyTests.swift
 * -------------------------
 * Layer: Tests
 * Description: Frecency, the use of notes and commands as one score that halves with time, and the recent searches list.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore

final class FrecencyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    func testEachUseAddsOneAndAKeyNeverUsedScoresZero() {
        var frecency = Frecency()
        XCTAssertEqual(frecency.score(of: "Plan.md", at: start), 0)
        frecency.record("Plan.md", at: start)
        frecency.record("Plan.md", at: start)
        XCTAssertEqual(frecency.score(of: "Plan.md", at: start), 2, accuracy: 1e-9)
    }

    func testAScoreHalvesEveryHalfLife() {
        var frecency = Frecency(halfLife: 7 * day)
        frecency.record("Plan.md", at: start)
        XCTAssertEqual(frecency.score(of: "Plan.md", at: start.addingTimeInterval(7 * day)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(frecency.score(of: "Plan.md", at: start.addingTimeInterval(14 * day)), 0.25, accuracy: 1e-9)
        XCTAssertEqual(frecency.score(of: "Plan.md", at: start.addingTimeInterval(-day)), 1, accuracy: 1e-9, "A date before the use counts no fading.")
    }

    func testOftenAndLatelyBeatOnceLongAgoAndOftenLongAgoFades() {
        var frecency = Frecency(halfLife: 7 * day)
        for useIndex in 0..<4 { frecency.record("Often.md", at: start.addingTimeInterval(Double(useIndex) * day)) }
        frecency.record("Once.md", at: start.addingTimeInterval(3 * day))
        let later = start.addingTimeInterval(4 * day)
        XCTAssertGreaterThan(frecency.score(of: "Often.md", at: later), frecency.score(of: "Once.md", at: later))
        XCTAssertLessThan(frecency.score(of: "Often.md", at: start.addingTimeInterval(80 * day)), 0.01)
    }

    func testOrderedPutsTheMostUsedFirstAndKeepsTheOrderOfKeysWithEqualScores() {
        var frecency = Frecency()
        frecency.record("b", at: start)
        frecency.record("c", at: start); frecency.record("c", at: start)
        XCTAssertEqual(frecency.ordered(["a", "b", "c", "d"], at: start), ["c", "b", "a", "d"])
    }

    func testTheBoostGrowsWithTheLogarithmOfTheScoreAndStopsAtTheCeiling() {
        var frecency = Frecency()
        XCTAssertEqual(frecency.boost(of: "x", at: start), 0)
        frecency.record("x", at: start)
        XCTAssertEqual(frecency.boost(of: "x", at: start), 2, accuracy: 1e-9, "One use adds the points of one doubling.")
        for _ in 0..<200 { frecency.record("x", at: start) }
        XCTAssertEqual(frecency.boost(of: "x", at: start), 6, accuracy: 1e-9, "Use never adds more than the ceiling.")
    }

    func testKeysThatFadedAreForgottenAndTheLeastUsedGoBeyondTheBound() {
        var frecency = Frecency(halfLife: day)
        frecency.record("Old.md", at: start)
        frecency.record("New.md", at: start.addingTimeInterval(30 * day))
        XCTAssertEqual(Set(frecency.entries.keys), ["New.md"])

        var crowded = Frecency()
        for keyIndex in 0..<(Frecency.maximumKeyCount + 20) {
            crowded.record("Note \(keyIndex).md", at: start)
            if keyIndex < 10 { crowded.record("Note \(keyIndex).md", at: start) }
        }
        XCTAssertEqual(crowded.entries.count, Frecency.maximumKeyCount)
        XCTAssertNotNil(crowded.entries["Note 0.md"], "The most used stay.")
    }

    func testARenamedNoteAndTheNotesOfARenamedFolderKeepTheirUse() {
        var frecency = Frecency()
        frecency.record("Old.md", at: start)
        frecency.record("Courses/Signals.md", at: start)
        frecency.record("Courses/Signals.md", at: start)
        frecency.rename("Old.md", to: "New.md")
        frecency.rename("Courses", to: "Classes")
        XCTAssertEqual(frecency.score(of: "New.md", at: start), 1, accuracy: 1e-9)
        XCTAssertEqual(frecency.score(of: "Classes/Signals.md", at: start), 2, accuracy: 1e-9)
        XCTAssertEqual(frecency.score(of: "Old.md", at: start), 0)
        XCTAssertEqual(frecency.score(of: "Courses/Signals.md", at: start), 0)
        frecency.remove("Classes")
        XCTAssertEqual(frecency.score(of: "Classes/Signals.md", at: start), 0)
        XCTAssertEqual(frecency.score(of: "New.md", at: start), 1, accuracy: 1e-9, "A deleted folder leaves the other notes alone.")
    }

    func testItSurvivesBeingStoredAsJSON() throws {
        var frecency = Frecency(halfLife: 3 * day)
        frecency.record("Plan.md", at: start)
        let restored = try JSONDecoder().decode(Frecency.self, from: JSONEncoder().encode(frecency))
        XCTAssertEqual(restored, frecency)
        XCTAssertEqual(restored.halfLife, 3 * day)
    }

    // MARK: Recent searches

    func testRecentSearchesListTheNewestFirstEachOnceAndNeverMoreThanTheBound() {
        var searches = RecentSearches()
        searches.record("budget")
        searches.record("  trip plan ")
        searches.record("BUDGET")
        searches.record("   ")
        XCTAssertEqual(searches.queries, ["BUDGET", "trip plan"])
        for number in 0..<20 { searches.record("search \(number)") }
        XCTAssertEqual(searches.queries.count, RecentSearches.maximumCount)
        XCTAssertEqual(searches.queries.first, "search 19")
    }

    func testRecentSearchesCanBeRemovedAndCleared() {
        var searches = RecentSearches(queries: ["tag:#course", "trip", "tag:#idea", "trip"])
        XCTAssertEqual(searches.queries, ["tag:#course", "trip", "tag:#idea"], "Reading a stored list drops repeats.")
        searches.remove("trip")
        XCTAssertEqual(searches.queries, ["tag:#course", "tag:#idea"])
        searches.removeAll()
        XCTAssertTrue(searches.queries.isEmpty)
    }
}
