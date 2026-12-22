/**
 * File: MacTextSubstitutionsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The Mac's automatic text changes are off in a note until chosen in its menus, and the choice is kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacTextSubstitutionsTests: XCTestCase {
    private func noteTextView() throws -> MarkdownMacTextView {
        try XCTUnwrap(MarkdownMacTextView.makeScrollableTextView().documentView as? MarkdownMacTextView)
    }

    func testANoteStartsWithEveryAutomaticChangeOff() throws {
        let textView = try noteTextView()
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isAutomaticTextReplacementEnabled = true
        textView.smartInsertDeleteEnabled = true
        MacTextSubstitutions().apply(to: textView)
        XCTAssertEqual(MacTextSubstitutions(of: textView), [])
        XCTAssertFalse(textView.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(textView.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(textView.smartInsertDeleteEnabled)
    }

    func testAChoiceInTheEditMenuIsReportedAndAppliedToAnotherNote() throws {
        let textView = try noteTextView()
        MacTextSubstitutions().apply(to: textView)
        var chosen = MacTextSubstitutions()
        textView.substitutionsWereChosen = { choice in chosen = choice }
        textView.toggleAutomaticSpellingCorrection(nil)
        textView.toggleAutomaticQuoteSubstitution(nil)
        XCTAssertEqual(chosen, [.spellingCorrection, .smartQuotes])

        let otherNote = try noteTextView()
        chosen.apply(to: otherNote)
        XCTAssertTrue(otherNote.isAutomaticSpellingCorrectionEnabled)
        XCTAssertTrue(otherNote.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(otherNote.isAutomaticDashSubstitutionEnabled)
        textView.toggleAutomaticSpellingCorrection(nil)
        XCTAssertEqual(chosen, .smartQuotes)
    }

    /// Edit > Substitutions > Show Substitutions: the panel's boxes set the text view's switches and send it no menu action.
    func testAChoiceInTheSubstitutionsPanelIsReportedAndOneThatIsAppliedIsNot() throws {
        let textView = try noteTextView()
        MacTextSubstitutions().apply(to: textView)
        var choices: [MacTextSubstitutions] = []
        textView.substitutionsWereChosen = { choice in choices.append(choice) }
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticTextReplacementEnabled = true
        XCTAssertEqual(choices, [.smartDashes, [.smartDashes, .textReplacement]])
        MacTextSubstitutions.smartQuotes.apply(to: textView)
        XCTAssertEqual(MacTextSubstitutions(of: textView), .smartQuotes)
        XCTAssertEqual(choices.count, 2)
        textView.toggleAutomaticQuoteSubstitution(nil)
        XCTAssertEqual(choices.last, [])
    }
}
#endif
