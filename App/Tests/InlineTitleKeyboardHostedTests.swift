/**
 * File: InlineTitleKeyboardHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The inline title's keyboard on the iPhone and the iPad: a name is typed without corrections, so Return
 *              keeps every word typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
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
}
#endif
