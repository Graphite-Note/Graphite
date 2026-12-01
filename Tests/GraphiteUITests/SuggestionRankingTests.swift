/**
 * File: SuggestionRankingTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Link and tag suggestions ordered by how often and how lately each was chosen (the shared `Frecency`, in
 *              the `suggestions` domain of `VaultUsageStore`): an exact name first, then use, then the matching order.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class SuggestionRankingTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let halfLife = FrecencyDomain.suggestions.halfLife

    func testSuggestionScoresHalveEveryTwoDays() {
        XCTAssertEqual(halfLife, 2 * 24 * 3_600)
        var frecency = Frecency(halfLife: halfLife)
        frecency.record("link:A.md", at: start)
        XCTAssertEqual(frecency.score(of: "link:A.md", at: start + halfLife), 0.5, accuracy: 0.000_1)
    }

    func testFrequentAndRecentChoicesComeFirstAfterAnExactNameAndTheRestKeepTheirOrder() {
        var frecency = Frecency(halfLife: halfLife)
        let now = start + 10 * 24 * 3_600
        for _ in 0..<3 { frecency.record("Weekly", at: now - 60) }
        frecency.record("Recipes", at: now - 30)
        // Chosen once twelve days ago: below the threshold, it keeps its place.
        frecency.record("Old", at: start - 2 * 24 * 3_600)
        let matches = ["Projects", "Old", "Recipes", "Plan", "Weekly"]
        let ranked = SuggestionRanking.ranked(matches, by: frecency, at: now, key: { name in name }, keepsFirst: { name in name == "Plan" })
        XCTAssertEqual(ranked, ["Plan", "Weekly", "Recipes", "Projects", "Old"])
    }

    func testEqualScoresKeepTheMatchingOrder() {
        var frecency = Frecency(halfLife: halfLife)
        frecency.record("b", at: start)
        frecency.record("a", at: start)
        XCTAssertEqual(SuggestionRanking.ranked(["x", "b", "a"], by: frecency, at: start) { name in name }, ["b", "a", "x"])
    }

    func testTagKeysIgnoreCaseAndLinkKeysNameThePath() {
        XCTAssertEqual(SuggestionRanking.tagKey("Travel/Japan"), SuggestionRanking.tagKey("travel/japan"))
        XCTAssertEqual(SuggestionRanking.linkKey("Notes/Plan.md"), "link:Notes/Plan.md")
    }

    func testTheStoreKeepsEachVaultsSuggestionScoresOnTheDevice() throws {
        let suiteName = "SuggestionRankingTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = UUID()
        let store = VaultUsageStore(defaults: defaults)
        store.record("tag:travel", in: .suggestions, forVault: vault, at: start)
        store.record("tag:travel", in: .suggestions, forVault: vault, at: start)
        XCTAssertEqual(store.frecency(.files, forVault: vault).score(of: "tag:travel", at: start), 0, "Kept apart from opened files.")
        let reread = VaultUsageStore(defaults: defaults)
        XCTAssertEqual(reread.frecency(.suggestions, forVault: vault).score(of: "tag:travel", at: start), 2, accuracy: 0.000_1)
        reread.forgetVault(vault)
        XCTAssertTrue(VaultUsageStore(defaults: defaults).frecency(.suggestions, forVault: vault).isEmpty)
    }
}
