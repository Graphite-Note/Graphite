/**
 * File: ParagraphEditingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The Paragraph menu's Body, on headings alone and in quotes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class ParagraphEditingTests: XCTestCase {
    private func bodyText(of text: String) -> String? {
        let source = text as NSString
        return ParagraphEditing.removingHeadingMarks(in: source, selection: NSRange(location: 0, length: source.length))
            .map { edit in source.replacingCharacters(in: edit.range, with: edit.replacement) }
    }

    func testBodyTakesTheHeadingMarksOffInAQuoteToo() {
        XCTAssertEqual(bodyText(of: "## Title"), "Title")
        XCTAssertEqual(bodyText(of: "> # Title"), "> Title")
        XCTAssertEqual(bodyText(of: "> [!note] Name\n> > ### Title\n> text"), "> [!note] Name\n> > Title\n> text")
        XCTAssertEqual(bodyText(of: "#   - nested item"), "  - nested item", "A list item keeps its indentation")
        XCTAssertNil(bodyText(of: "> text"))
        XCTAssertNil(bodyText(of: "#tag"))
    }
}
