/**
 * File: PDFFindNavigationTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Which match of a search in a PDF is shown: the first on or after the page in view, and Find Next and
 *              Find Previous wrapping at both ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/11/2026
 */

import XCTest
import GraphiteCore

final class PDFFindNavigationTests: XCTestCase {
    func testTheFirstMatchShownIsTheFirstOnOrAfterThePageInView() {
        let pages = [0, 0, 3, 5, 5]
        XCTAssertEqual(PDFFindNavigation.firstMatchIndex(matchPageIndexes: pages, startingPageIndex: 0, isSearchComplete: false), 0)
        XCTAssertEqual(PDFFindNavigation.firstMatchIndex(matchPageIndexes: pages, startingPageIndex: 3, isSearchComplete: false), 2)
        XCTAssertEqual(PDFFindNavigation.firstMatchIndex(matchPageIndexes: pages, startingPageIndex: 4, isSearchComplete: true), 3)
    }

    func testMatchesOnlyBeforeThePageInViewWaitForTheEndOfTheSearchThenTheFirstIsShown() {
        let pages = [1, 2]
        XCTAssertNil(PDFFindNavigation.firstMatchIndex(matchPageIndexes: pages, startingPageIndex: 6, isSearchComplete: false),
                     "A match after the page in view can still come.")
        XCTAssertEqual(PDFFindNavigation.firstMatchIndex(matchPageIndexes: pages, startingPageIndex: 6, isSearchComplete: true), 0)
        XCTAssertNil(PDFFindNavigation.firstMatchIndex(matchPageIndexes: [], startingPageIndex: 0, isSearchComplete: true))
    }

    func testAMatchFoundIsShownAtOnceExactlyWhenTheFirstMatchIndexWouldPickIt() {
        for startingPageIndex in 0...4 {
            for pageIndex in 0...4 {
                XCTAssertEqual(PDFFindNavigation.showsMatchAsFound(onPageIndex: pageIndex, startingPageIndex: startingPageIndex),
                               PDFFindNavigation.firstMatchIndex(matchPageIndexes: [pageIndex], startingPageIndex: startingPageIndex, isSearchComplete: false) == 0)
            }
        }
    }

    func testNextAndPreviousWrapAtBothEnds() {
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 0, moving: .forward, matchCount: 3), 1)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 2, moving: .forward, matchCount: 3), 0)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 0, moving: .backward, matchCount: 3), 2)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 2, moving: .backward, matchCount: 3), 1)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 0, moving: .forward, matchCount: 1), 0)
    }

    func testWithNoMatchShownNextStartsAtTheFirstAndPreviousAtTheLast() {
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: nil, moving: .forward, matchCount: 4), 0)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: nil, moving: .backward, matchCount: 4), 3)
        XCTAssertEqual(PDFFindNavigation.matchIndex(after: 9, moving: .forward, matchCount: 4), 0, "A match past the end, from a search before, starts again.")
        XCTAssertNil(PDFFindNavigation.matchIndex(after: nil, moving: .forward, matchCount: 0))
        XCTAssertNil(PDFFindNavigation.matchIndex(after: 0, moving: .backward, matchCount: 0))
    }
}
