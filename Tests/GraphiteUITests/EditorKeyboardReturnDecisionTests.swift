/**
 * File: EditorKeyboardReturnDecisionTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: When a note that lost the keyboard gets it back: after a palette or a sheet has gone, not after a person put
 *              the keyboard away in a field that stays.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import XCTest
@testable import GraphiteUI

final class EditorKeyboardReturnDecisionTests: XCTestCase {
    private typealias Sighting = EditorKeyboardReturnDecision.Sighting

    func testTheKeyboardComesBackOnceAPaletteHasFadedOut() {
        var decision = EditorKeyboardReturnDecision()
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldEditing: true, isFieldShown: true), at: .seconds(1)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldShown: true), at: .seconds(5)), .wait, "Its field is still fading out.")
        XCTAssertEqual(decision.outcome(of: Sighting(), at: .seconds(5.3)), .giveBack)
    }

    func testTheKeyboardWaitsForASheetHoweverLongItIsUp() {
        var decision = EditorKeyboardReturnDecision()
        XCTAssertEqual(decision.outcome(of: Sighting(isCovered: true), at: .seconds(1)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(isCovered: true), at: .seconds(600)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(), at: .seconds(601)), .giveBack)
    }

    /// The sidebar's filter stays in the window: Done on the keyboard there means the keyboard is to go.
    func testAFieldThatStaysWithoutTheKeyboardKeepsItAway() {
        var decision = EditorKeyboardReturnDecision()
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldEditing: true, isFieldShown: true), at: .seconds(1)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldShown: true), at: .seconds(2)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldShown: true), at: .seconds(3)), .forget)
    }

    func testAFieldTakenUpAgainStartsTheFadeOver() {
        var decision = EditorKeyboardReturnDecision()
        _ = decision.outcome(of: Sighting(isFieldShown: true), at: .seconds(1))
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldEditing: true, isFieldShown: true), at: .seconds(1.5)), .wait)
        XCTAssertEqual(decision.outcome(of: Sighting(isFieldShown: true), at: .seconds(9)), .wait)
    }
}
