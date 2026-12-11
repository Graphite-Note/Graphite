/**
 * File: UiBasesCardGridTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: How many columns of cards a base's gallery holds at a width, its margins, and one card a row on a phone
 *              (two on an iPad) at the accessibility text sizes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteUI

/// How many columns of cards a width holds, and the margins around them.
final class UiBasesCardGridTests: XCTestCase {
    func testAPhoneShowsTwoColumnsOfSmallerCards() {
        // An iPhone 17 Pro is 402 points wide; a base inside a note there is about 336.
        for width: CGFloat in [402, 336] {
            let metrics = BaseCardGridMetrics(availableWidth: width, preferredCardWidth: 220)
            XCTAssertEqual(metrics.columnCount, 2, "at \(width) points")
            XCTAssertTrue(metrics.isCompact)
            XCTAssertEqual(metrics.padding, 12)
        }
    }

    /// At the largest text size two cards a row on an iPhone cut "Mushroom risotto" to "Mush-room…" (second persona review,
    /// 2026-12-11).
    func testAtTheAccessibilityTextSizesAPhoneShowsOneCardARowAndAnIPadTwo() {
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 402, preferredCardWidth: 220, isAccessibilityTextSize: true).columnCount, 1)
        // An iPad Air 11-inch in portrait: 820 − 2 × 16 = 788; (788 + 16) / (280 + 16) = 2.7.
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 820, preferredCardWidth: 220, isAccessibilityTextSize: true).columnCount, 2)
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 820, preferredCardWidth: 220).columnCount, 3, "Unchanged at the other sizes.")
    }

    func testAWidthTooNarrowForTwoMinimumCardsShowsOne() {
        let metrics = BaseCardGridMetrics(availableWidth: 300, preferredCardWidth: 220)
        XCTAssertEqual(metrics.columnCount, 1)
    }

    func testAWideViewFitsAsManyCardsOfTheCardSizeAsItCan() {
        // 800 − 2 × 16 margin = 768; (768 + 16) / (220 + 16) = 3.3.
        let metrics = BaseCardGridMetrics(availableWidth: 800, preferredCardWidth: 220)
        XCTAssertEqual(metrics.columnCount, 3)
        XCTAssertFalse(metrics.isCompact)
        XCTAssertEqual(metrics.padding, 16)
    }

    func testUnusableWidthsAndCardSizesStillGiveOneColumnOrMore() {
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 0, preferredCardWidth: 220).columnCount, 1)
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: .infinity, preferredCardWidth: 220).columnCount, 1)
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 800, preferredCardWidth: -12).columnCount, 14, "A card size under 40 counts as 40.")
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 800, preferredCardWidth: .nan).columnCount, 14)
    }

    func testPaperRoundsToTheNearestCountWithoutGoingUnderTheNarrowestCard() {
        // 680 − 2 × 16 margin = 648; (648 + 16) / (220 + 16) = 2.8: two stretched cards on screen, three on paper.
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 680, preferredCardWidth: 220).columnCount, 2)
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 680, preferredCardWidth: 220, isPrinted: true).columnCount, 3)
        // 3.3 stays 3 on paper too.
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 800, preferredCardWidth: 220, isPrinted: true).columnCount, 3)
        // A card size near the narrowest card: rounding up would make cards under 140 points.
        // 648 + 16 = 664; 664 / (150 + 16) = 4.0 → 4; 664 / (140 + 16) = 4.26, so 4 is the most.
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 680, preferredCardWidth: 150, isPrinted: true).columnCount, 4)
        XCTAssertEqual(BaseCardGridMetrics(availableWidth: 680, preferredCardWidth: 145, isPrinted: true).columnCount, 4)
    }
}
