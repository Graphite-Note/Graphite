/**
 * File: BaseAlivenessTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The rules behind a base's motion: what counts as a press, when rows travel, how groups keep their
 *              identity, when words fold away, and how a column's edge gives past its limits.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class BaseAlivenessTests: XCTestCase {
    func testAMovementPastTheLimitIsNoPress() {
        let start = CGPoint(x: 100, y: 100)
        XCTAssertTrue(BasePressTracker.isStillPress(from: start, to: CGPoint(x: 104, y: 104)))
        XCTAssertFalse(BasePressTracker.isStillPress(from: start, to: CGPoint(x: 100, y: 109)))
    }

    func testAReleaseShowsThePressAndALaterCancelLeavesItAlone() {
        let tracker = BasePressTracker(clock: LiveApplicationClock())
        var shown: [Bool] = []
        tracker.setPressed = { isPressed in shown.append(isPressed) }
        tracker.begin(at: .zero)
        tracker.end()
        tracker.cancel()
        XCTAssertEqual(shown, [true])
    }

    func testAScrollEndsThePressBeforeItShows() {
        let tracker = BasePressTracker(clock: LiveApplicationClock())
        var shown: [Bool] = []
        tracker.setPressed = { isPressed in shown.append(isPressed) }
        tracker.begin(at: .zero)
        tracker.move(to: CGPoint(x: 0, y: 30))
        tracker.end()
        XCTAssertEqual(shown, [false])
    }

    func testRowsTravelUpToTheLimit() throws {
        XCTAssertNotNil(BaseRowMotion.arrangement(of: [try group(key: "a", rowCount: BaseRowMotion.maximumAnimatedRows)]))
        XCTAssertNil(BaseRowMotion.arrangement(of: [try group(key: "a", rowCount: BaseRowMotion.maximumAnimatedRows), try group(key: "b", rowCount: 1)]))
    }

    func testAGroupKeepsItsIdentityWhenTheOneBeforeItGoes() throws {
        let first = try group(key: "a", rowCount: 1)
        let second = try group(key: "b", rowCount: 1)
        XCTAssertEqual(BaseRowMotion.identified([first, second])[1].id, BaseRowMotion.identified([second])[0].id)
        XCTAssertNotEqual(BaseRowMotion.identified([second, second])[0].id, BaseRowMotion.identified([second, second])[1].id)
    }

    func testWordsFoldAwayOnlyWhereTheyDoNotFit() {
        XCTAssertTrue(StretchingWording<Text>.fits(needed: nil, offered: 10))
        XCTAssertTrue(StretchingWording<Text>.fits(needed: 80.2, offered: 80))
        XCTAssertFalse(StretchingWording<Text>.fits(needed: 81, offered: 80))
    }

    func testAColumnEdgePastItsLimitGivesALittleAndSavesTheLimit() {
        let resize = BaseColumnResize(property: .file("name"), startWidth: 120, translation: -500, layoutDirection: .leftToRight)
        XCTAssertEqual(resize.width, CGFloat(BaseView.minimumColumnWidth))
        XCTAssertTrue(resize.isPastLimit)
        #if os(macOS)
        XCTAssertEqual(resize.shownWidth, resize.width)
        #else
        XCTAssertLessThan(resize.shownWidth, resize.width)
        XCTAssertGreaterThan(resize.shownWidth, resize.width - BaseColumnResize.maximumGive)
        #endif
        XCTAssertFalse(BaseColumnResize(property: .file("name"), startWidth: 120, translation: 20, layoutDirection: .leftToRight).isPastLimit)
    }

    private func group(key: String, rowCount: Int) throws -> BaseVisibleGroup {
        let rows = try (0..<rowCount).map { number in
            BaseResultRow(path: try VaultPath("\(key)\(number).md"), cells: [], presentation: BaseRowPresentation())
        }
        let resultGroup = BaseResultGroup(id: 0, key: .value(.string(key)), rows: rows, summaries: [:])
        return BaseVisibleGroup(group: resultGroup, rows: rows)
    }
}
