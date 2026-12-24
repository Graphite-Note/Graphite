/**
 * File: HeadingShownTextTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A list of headings shows a heading's words, without the Markdown around them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class HeadingShownTextTests: XCTestCase {
    func testAHeadingIsListedWithoutItsMarkup() {
        for (heading, shown) in [
            ("**Bold** and `code` and ==light== and ~~gone~~", "Bold and code and light and gone"),
            ("*Italic **and bold***, _so_ __too__", "Italic and bold, so too"),
            ("***Both***", "Both"),
            ("See [[Notes/Recipes#Pasta|my *recipes*]] and [[Recipes#Pasta]]", "See my recipes and Recipes > Pasta"),
            ("[The **site**](https://example.com/a_b_c)", "The site"),
            ("Speed $v_0 * t * 2$ of `__init__`", "Speed v_0 * t * 2 of __init__"),
            ("Kept %%not this%% words", "Kept  words"),
            (#"\*Not italic\* and 1\. First"#, "*Not italic* and 1. First"),
            ("<span style=\"color:#e05a52\">**Red**</span>", "Red"),
            ("مقدمة **في** الهندسة", "مقدمة في الهندسة"),
        ] {
            XCTAssertEqual(HeadingShownText.text(of: heading), shown)
        }
    }

    func testCharactersThatAreNoMarkupStay() {
        for heading in ["1. Introduction", "a == b and c == d", "2 * 3 * 4", "snake_case_name", "P(A|B)", "$5 and $10", "C#", "[1] First", "**", "100 % and 20 %",
                        String(repeating: "*a ", count: 1_000)] {
            XCTAssertEqual(HeadingShownText.text(of: heading), heading)
        }
    }
}
