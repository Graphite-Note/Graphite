/**
 * File: InlineTitleKeyboardHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The inline title's field on the iPhone and the iPad: a name is typed without corrections, so Return keeps
 *              every word typed, and it stands on the side its first letter, or the vault, is read from.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class InlineTitleKeyboardHostedTests: XCTestCase {
    /// "Shopping list" confirmed with Return was saved as Shopping.md: the keyboard took the retyped title for one word and
    /// Return accepted its first word as the correction (second persona review, 2026-12-11).
    func testTheTitleIsTypedWithoutCorrectionsSoReturnKeepsEveryWord() throws {
        let editor = InlineTitleEditor()
        let field = try XCTUnwrap(editor.subviews.compactMap { view in view as? UITextView }.first, "the title's text view")
        XCTAssertEqual(field.autocorrectionType, .no)
        XCTAssertEqual(field.spellCheckingType, .no)
        XCTAssertEqual(field.inlinePredictionType, .no)
        XCTAssertEqual(field.autocapitalizationType, .sentences, "A name still starts with a capital.")
        XCTAssertEqual(field.returnKeyType, .next)
    }

    /// The title that can be renamed kept the app's side, while the title only shown stood on that of its first letter or,
    /// without one, on that of the vault.
    func testTheTitleStandsOnTheSideOfItsFirstLetterOrOfTheVaultAlsoWhileItIsTyped() throws {
        let editor = InlineTitleEditor()
        let field = try XCTUnwrap(editor.subviews.compactMap { view in view as? UITextView }.first, "the title's text view")
        func alignment(of name: String, inVaultFromRightToLeft runsFromRightToLeft: Bool) -> NSTextAlignment {
            editor.show(name: name, font: .preferredFont(forTextStyle: .title1), color: .label, runsFromRightToLeft: runsFromRightToLeft)
            return field.textAlignment
        }
        XCTAssertEqual(alignment(of: "2026", inVaultFromRightToLeft: false), .natural)
        XCTAssertEqual(alignment(of: "2026", inVaultFromRightToLeft: true), .right)
        XCTAssertEqual(alignment(of: "Plan", inVaultFromRightToLeft: true), .natural)
        XCTAssertEqual(alignment(of: "خطة", inVaultFromRightToLeft: false), .right)
        field.text = "Plan"
        editor.textViewDidChange(field)
        XCTAssertEqual(field.textAlignment, .natural)
    }
}
#endif
