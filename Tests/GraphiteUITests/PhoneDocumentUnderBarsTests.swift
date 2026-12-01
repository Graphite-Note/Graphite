/**
 * File: PhoneDocumentUnderBarsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The note's text view under the phone's glass bars: which edges it reaches, the insets that keep its first
 *              and last lines clear of the bars, and the scroll indicator following the bottom bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

final class PhoneDocumentUnderBarsTests: XCTestCase {
    func testOnlyAPhoneAsWideAsAPhoneRunsTheNoteUnderItsBars() {
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: true, isCompactWidth: true), [.top, .bottom])
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: true, isCompactWidth: false), [], "A wide phone in landscape has no bottom bar.")
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: false, isCompactWidth: true), [], "An iPad window as narrow as a phone keeps its layout.")
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: false, isCompactWidth: false), [])
    }

    /// Under the bottom bar the last line scrolls above it; with the keyboard up the view already ends above the
    /// keyboard, so the keyboard's height reported as covered is not added again.
    func testTheCoveredBottomIsAnInsetOnlyWhileTheTextReachesTheScreensBottom() {
        XCTAssertEqual(PhoneDocumentUnderBars.contentBottomInset(covered: 92, reachesWindowBottom: true), 92)
        XCTAssertEqual(PhoneDocumentUnderBars.contentBottomInset(covered: 56, reachesWindowBottom: false), 0)
    }

    func testTheScrollIndicatorFollowsTheBottomBar() {
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 92, homeIndicator: 34, isBottomBarHiddenByScroll: false), 92)
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 92, homeIndicator: 34, isBottomBarHiddenByScroll: true), 34)
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 0, homeIndicator: 34, isBottomBarHiddenByScroll: true), 0,
                       "With the keyboard up nothing covers the view's bottom.")
    }

    /// A note opened at its top shows its first line below the navigation bar; a note scrolled into does not move when
    /// the covered top changes.
    func testANoteAtItsTopStaysAtItsTopAndAScrolledNoteDoesNotMove() {
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: 0, previousTop: 0, newTop: 101), -101)
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: -101, previousTop: 101, newTop: 0), 0)
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: 640, previousTop: 0, newTop: 101), 640)
    }
}
