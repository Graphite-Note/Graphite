/**
 * File: PhoneDocumentUnderBarsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The note's text view under the phone's glass bars: which edges it reaches, the insets that keep its first
 *              and last lines clear of the bars, and the scroll indicator following the bottom bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

final class PhoneDocumentUnderBarsTests: XCTestCase {
    /// In every width: iPhone Duo's open display is as wide as a small iPad and has the same home indicator to run under.
    func testAPhoneRunsTheNoteUnderItsBarsAndAnIPadDoesNot() {
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: true), [.top, .bottom])
        XCTAssertEqual(PhoneDocumentUnderBars.edges(isPhone: false), [], "An iPad window as narrow as a phone keeps its layout.")
    }

    /// Under the bottom bar or the keyboard the last line scrolls above it; a view that ends above them is covered by
    /// neither.
    func testTheCoveredBottomIsAnInsetOnlyWhileTheTextReachesTheScreensBottom() {
        XCTAssertEqual(PhoneDocumentUnderBars.contentBottomInset(covered: 92, reachesWindowBottom: true), 92)
        XCTAssertEqual(PhoneDocumentUnderBars.contentBottomInset(covered: 56, reachesWindowBottom: false), 0)
    }

    func testTheScrollIndicatorFollowsTheBottomBar() {
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 92, homeIndicator: 34, isBottomBarHiddenByScroll: false), 92)
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 92, homeIndicator: 34, isBottomBarHiddenByScroll: true), 34)
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 0, homeIndicator: 34, isBottomBarHiddenByScroll: true), 0)
        XCTAssertEqual(PhoneDocumentUnderBars.indicatorBottomInset(covered: 380, homeIndicator: 34, isBottomBarHiddenByScroll: true), 380,
                       "The indicator ends above the keyboard also after a scroll hid the bar.")
    }

    /// The numbers of a closed iPhone Duo, 678 points high: its keyboard and the bar take 360, and SwiftUI said 416 or 56.
    @MainActor func testAKeyboardCoversWhatItReachesWhateverSwiftUISays() {
        func covered(_ safeAreaBottom: CGFloat, keyboardTop: CGFloat?) -> CGFloat {
            PhoneKeyboardCover().coveredBottom(safeAreaBottom: safeAreaBottom, documentBottom: 678, keyboardTop: keyboardTop)
        }
        XCTAssertEqual(covered(360, keyboardTop: 318), 360)
        XCTAssertEqual(covered(416, keyboardTop: 318), 360, "The bar above the keyboard counted twice.")
        XCTAssertEqual(covered(56, keyboardTop: 318), 360, "The bar alone: the last lines stood behind the keyboard.")
        XCTAssertEqual(covered(304, keyboardTop: 318), 360, "The keyboard without its bar.")
        XCTAssertEqual(covered(92, keyboardTop: nil), 92, "The bottom bar and the home indicator.")
        XCTAssertEqual(covered(34, keyboardTop: 678), 34, "A keyboard that ends below the note covers nothing of it.")
    }

    /// The numbers of an iPhone 17 Pro. The keyboard says where it stands only once the finger lifts, and in the background
    /// nothing at all.
    @MainActor func testTheRoomFollowsAFingerThatPullsTheKeyboardDown() {
        let cover = PhoneKeyboardCover()
        func covered(_ safeAreaBottom: CGFloat, keyboardTop: CGFloat? = 490) -> CGFloat {
            cover.coveredBottom(safeAreaBottom: safeAreaBottom, documentBottom: 874, keyboardTop: keyboardTop)
        }
        XCTAssertEqual([384, 261, 149, 384].map { safeAreaBottom in covered(safeAreaBottom) }, [384, 261, 149, 384])
        XCTAssertEqual(covered(34), 34, "The app is in the background.")
        XCTAssertEqual(covered(34, keyboardTop: nil), 34)
        XCTAssertEqual(covered(56), 384, "The next keyboard, which SwiftUI has left out.")
    }

    // MARK: The place being written

    private func offset(showing top: CGFloat, height: CGFloat = 24, from currentOffset: CGFloat) -> CGFloat? {
        KeyboardRoom.offset(showing: CGRect(x: 20, y: top, width: 2, height: height), currentOffset: currentOffset, viewHeight: 874,
                            coveredTop: 116, coveredBottom: 388)
    }

    /// A note of a few lines, tapped below its text, slid under the navigation bar though all of it fits above the keyboard.
    func testAPlaceAboveTheKeyboardMovesNothing() {
        XCTAssertNil(offset(showing: 40, from: -116))
        XCTAssertNil(offset(showing: 340, from: -116), "It ends 6 points above the keyboard.")
    }

    func testAPlaceBehindTheKeyboardComesJustAboveIt() {
        XCTAssertEqual(offset(showing: 500, from: -116), 500 + 24 + 12 - (874 - 388))
        XCTAssertEqual(offset(showing: 1_200, from: 600), 1_200 + 24 + 12 - (874 - 388))
        XCTAssertNil(offset(showing: 1_200, from: 800), "It stands 62 points above the keyboard already.")
    }

    func testAScrollForTheKeyboardIsTakenBackOnlyJustAfterItBeganAndOnItsWay() {
        let scroll = KeyboardRoomScroll(start: -24, end: -2, startTime: 100)
        XCTAssertTrue(scroll.canBeTakenBack(at: 100.008, offset: -24))
        XCTAssertTrue(scroll.canBeTakenBack(at: 100.1, offset: -12))
        XCTAssertFalse(scroll.canBeTakenBack(at: 100.5, offset: -2), "It is over, and the person reads there.")
        XCTAssertFalse(scroll.canBeTakenBack(at: 100.1, offset: 700), "A jump has moved the note since.")
    }

    func testAPlaceUnderTheNavigationBarComesBelowIt() {
        XCTAssertEqual(offset(showing: 300, from: 250), 300 - 12 - 116)
        XCTAssertEqual(offset(showing: 0, from: 40), -116, "Never past the note's top.")
    }

    /// A tall field, such as a long table cell, keeps its start in sight.
    func testATallPlaceIsNotScrolledPastItsStart() {
        XCTAssertEqual(offset(showing: 200, height: 600, from: 0), 200 - 12 - 116)
    }

    /// The system asks for the last line with all the empty room below it, which scrolled a note of two lines.
    func testTheRoomBelowTheTextIsNotScrolledIntoSight() {
        let lastLine = CGRect(x: 28, y: 127, width: 346, height: 438)
        XCTAssertEqual(KeyboardRoom.withoutRoomBelowText(lastLine, textBottom: 175), CGRect(x: 28, y: 127, width: 346, height: 48))
        XCTAssertEqual(KeyboardRoom.withoutRoomBelowText(lastLine, textBottom: 900), lastLine, "A line in the middle of the note.")
    }

    // MARK: The cover's height

    /// The cover shrank as the keyboard came, and the page jumped up under the finger.
    func testTheKeyboardDoesNotChangeTheHeightACoverIsSizedFrom() {
        let window = CGSize(width: 402, height: 874)
        var height = PageHeaderViewHeight()
        height.follow(viewSize: CGSize(width: 402, height: 700), windowSize: window)
        height.isKeyboardUp = true
        height.follow(viewSize: CGSize(width: 402, height: 410), windowSize: window)
        XCTAssertEqual(height.height, 700)
        height.follow(viewSize: CGSize(width: 402, height: 760), windowSize: window)
        XCTAssertEqual(height.height, 760)
        height.follow(viewSize: CGSize(width: 300, height: 410), windowSize: window)
        XCTAssertEqual(height.height, 410, "Another width is another layout.")
        height.follow(viewSize: CGSize(width: 300, height: 350), windowSize: CGSize(width: 874, height: 402))
        XCTAssertEqual(height.height, 350, "So is a turned window.")
    }

    /// The cover kept the size it had in the whole height of an upright iPad after Split Down.
    func testACoverFollowsAViewThatASplitMadeLessTall() {
        let window = CGSize(width: 1032, height: 1376)
        var height = PageHeaderViewHeight()
        height.follow(viewSize: CGSize(width: 1032, height: 1200), windowSize: window)
        height.follow(viewSize: CGSize(width: 1032, height: 600), windowSize: window)
        XCTAssertEqual(height.height, 600)

        height.isKeyboardUp = true
        height.follow(viewSize: CGSize(width: 1032, height: 300), windowSize: window)
        XCTAssertEqual(height.height, 600, "The keyboard took the rest.")
        height.isKeyboardUp = false
        height.follow(viewSize: CGSize(width: 1032, height: 500), windowSize: window)
        XCTAssertEqual(height.height, 500, "What the view has once the keyboard is gone is its height.")
    }

    /// A note opened at its top shows its first line below the navigation bar; a note scrolled into does not move when
    /// the covered top changes.
    func testANoteAtItsTopStaysAtItsTopAndAScrolledNoteDoesNotMove() {
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: 0, previousTop: 0, newTop: 101), -101)
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: -101, previousTop: 101, newTop: 0), 0)
        XCTAssertEqual(PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: 640, previousTop: 0, newTop: 101), 640)
    }
}
