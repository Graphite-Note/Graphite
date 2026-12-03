/**
 * File: PhoneBackButtonTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The iPhone's Back: where it goes and what it is called for a history, its long press menu, and when the
 *              swipe from the left edge goes back.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class PhoneBackButtonTests: XCTestCase {
    private func history(_ names: [String]) throws -> NavigationHistory {
        var history = NavigationHistory()
        for name in names { history.visit(try VaultPath(name)) }
        return history
    }

    private func displayName(_ path: VaultPath) -> String { path.stem }

    func testBackGoesToThePreviousNoteAndToTheFileListFromTheFirstNote() throws {
        // List → A → link B → link C.
        var history = try history(["A.md", "B.md", "C.md"])
        XCTAssertEqual(PhoneBackTarget(history: history), .previousNote(try VaultPath("B.md")))
        XCTAssertEqual(PhoneBackTarget(history: history).title(displayName: displayName), "B")
        XCTAssertEqual(PhoneBackTarget(history: history).accessibilityLabel(displayName: displayName), "Back to B")
        _ = history.move(steps: -1)
        XCTAssertEqual(PhoneBackTarget(history: history).title(displayName: displayName), "A", "On B, Back is labelled A.")
        _ = history.move(steps: -1)
        XCTAssertEqual(PhoneBackTarget(history: history), .fileList, "A was opened first: Back goes to the file list.")
        XCTAssertEqual(PhoneBackTarget(history: history).title(displayName: displayName), "Files")
        XCTAssertEqual(PhoneBackTarget(history: NavigationHistory()), .fileList)
        XCTAssertEqual(PhoneBackTarget(history: try self.history(["A.md"])), .fileList)
    }

    func testOpeningAgainTheNoteShownKeepsTheHistoryAndOpeningAnotherDropsWhatWasAhead() throws {
        // C, then C again through Find from the note: Back still goes to B.
        var history = try history(["A.md", "B.md", "C.md"])
        history.visit(try VaultPath("C.md"))
        XCTAssertEqual(PhoneBackTarget(history: history), .previousNote(try VaultPath("B.md")))
        // Back to A, then a link to D: B and C, ahead of A, are dropped, as a browser drops them.
        _ = history.move(steps: -2)
        history.visit(try VaultPath("D.md"))
        XCTAssertEqual(history.entries.map(\.name), ["A.md", "D.md"])
        XCTAssertEqual(PhoneBackTarget(history: history), .previousNote(try VaultPath("A.md")))
    }

    func testTheMenuListsEarlierNotesNearestFirstThenFilesThenLaterNotesUnderForward() throws {
        var history = try history(["A.md", "B.md", "C.md", "D.md"])
        _ = history.move(steps: -1)
        let menu = PhoneHistoryMenuContent(history: history, title: displayName)
        XCTAssertEqual(menu.backItems.map(\.id), [-1, -2, 0])
        guard case .note(let nearest) = menu.backItems.first else { return XCTFail("The nearest earlier note comes first.") }
        XCTAssertEqual(nearest.title, "B")
        XCTAssertEqual(menu.backItems.last, .files)
        XCTAssertEqual(menu.forwardEntries.map(\.title), ["D"])
        XCTAssertEqual(PhoneHistoryMenuContent(history: try self.history(["A.md"]), title: displayName).backItems, [.files],
                       "The first note's menu still offers Files.")
    }

    func testBackFromTheNoteOpenedFromTheFileListGoesToTheListNotToTheNoteShownBefore() throws {
        // List → A → link B, then the list again (a tag's search) → C, then a link to D.
        var history = try history(["A.md", "B.md", "C.md"])
        history.markCurrentAsOpenedFromFileList()
        XCTAssertEqual(PhoneBackTarget(history: history), .fileList, "C was opened from the list: Back goes there, as the system's does.")
        XCTAssertEqual(PhoneHistoryMenuContent(history: history, title: displayName).backItems, [.files], "The menu lists no note from before the list.")
        history.visit(try VaultPath("D.md"))
        XCTAssertEqual(PhoneBackTarget(history: history), .previousNote(try VaultPath("C.md")))
        XCTAssertEqual(PhoneHistoryMenuContent(history: history, title: displayName).backItems.map(\.id), [-1, 0])
    }

    func testTheSwipeGoesBackFromWhereTheFingerWasHeading() {
        let width: CGFloat = 402
        XCTAssertTrue(PhoneBackSwipeMotion.goesBack(translation: 260, velocity: 0, width: width), "A slow drag past the middle.")
        XCTAssertFalse(PhoneBackSwipeMotion.goesBack(translation: 150, velocity: 0, width: width), "A slow drag short of the middle stays.")
        XCTAssertTrue(PhoneBackSwipeMotion.goesBack(translation: 60, velocity: 900, width: width), "A quick flick counts as a long drag.")
        XCTAssertFalse(PhoneBackSwipeMotion.goesBack(translation: 300, velocity: -400, width: width), "A flick back toward the edge stays.")
        XCTAssertFalse(PhoneBackSwipeMotion.goesBack(translation: 300, velocity: 0, width: 0))
    }

    func testOnlyATouchInTheEdgeRegionCanBeTheSwipeAndMakeOtherPansWait() {
        XCTAssertTrue(PhoneBackSwipeMotion.beginsInEdgeRegion(x: 0))
        XCTAssertTrue(PhoneBackSwipeMotion.beginsInEdgeRegion(x: 12))
        XCTAssertTrue(PhoneBackSwipeMotion.beginsInEdgeRegion(x: PhoneBackSwipeMotion.edgeRegionWidth))
        XCTAssertFalse(PhoneBackSwipeMotion.beginsInEdgeRegion(x: 21), "A scroll that starts in the text never waits for the swipe.")
        XCTAssertFalse(PhoneBackSwipeMotion.beginsInEdgeRegion(x: 200))
        XCTAssertFalse(PhoneBackSwipeMotion.beginsInEdgeRegion(x: -1))
    }

    func testThePageUnderComesInFromAThirdOfTheWidthAndClears() {
        let width: CGFloat = 400
        XCTAssertEqual(PhoneBackSwipeMotion.topOffset(translation: -20, width: width), 0, "The note never moves left of its place.")
        XCTAssertEqual(PhoneBackSwipeMotion.topOffset(translation: 600, width: width), width)
        XCTAssertEqual(PhoneBackSwipeMotion.underOffset(topOffset: 0, width: width), -120, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.underOffset(topOffset: 200, width: width), -60, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.underOffset(topOffset: width, width: width), 0, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.dimming(topOffset: 0, width: width), PhoneBackSwipeMotion.underDimming, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.dimming(topOffset: width, width: width), 0, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.barOpacity(topOffset: 0, width: width), 1, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.barOpacity(topOffset: 100, width: width), 0.5, accuracy: 0.001)
        XCTAssertEqual(PhoneBackSwipeMotion.barOpacity(topOffset: 300, width: width), 0, accuracy: 0.001, "The bar's items are gone halfway.")
    }
}
