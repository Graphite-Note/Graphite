/**
 * File: HTMLCommentsOnALineTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: HTML comments on one line beside code, tags and colours, and lines with thousands of comments never closed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class HTMLCommentsOnALineTests: XCTestCase {
    private func prepared(_ markdown: String) -> String {
        ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
    }

    private func underlined(_ text: String) -> String { "\(ReadingMarkers.underlineStartMarker)\(text)\(ReadingMarkers.underlineEndMarker)" }

    /// The backtick of the comment made code of what is between it and the next one: the tags there were printed as written.
    func testABacktickInACommentOpensNoCode() {
        XCTAssertEqual(prepared("a <!-- it`s --> <u>b</u> `code`"), "a  \(underlined("b")) `code`")
        XCTAssertEqual(prepared("`a <!-- b` --> <u>c</u> `d`"), "`a <!-- b` --> \(underlined("c")) `d`", "A marker in code opens no comment.")
        XCTAssertEqual(prepared("[[N|the `x`]] <!-- `a --> <u>c</u>"), "[[N|the `x`]]  \(underlined("c"))")
        XCTAssertEqual(InlineHTMLStyleTags.found(in: "a <!-- it`s --> <small>b</small> `code`").elements.count, 1)
        XCTAssertEqual(InlineHTMLStyleTags.found(in: "text <!--\nit`s -->\n<small>b</small>\n`code`").elements.count, 1)
    }

    /// The colour ended at a tag no one sees, and the sizes too.
    func testAColourDoesNotEndInAComment() {
        let marked = prepared("<span style=\"color:#e03e3e\">x <!-- </span> --> y</span>")
        XCTAssertTrue(marked.hasSuffix("y\(ReadingMarkers.colorEndMarker)"), marked)
        let text = "<small>a <!-- </small> --> b</small>" as NSString
        XCTAssertEqual(InlineHTMLStyleTags.found(in: text).elements.map { element in text.substring(with: element.contentRange) }, ["a <!-- </small> --> b"])
    }

    func testEveryKindOfCommentOnALineIsHidden() {
        XCTAssertEqual(prepared("<!-->x<!--->y<!---->z"), "xyz")
        XCTAssertEqual(prepared("a <!-- 👩‍🔬 e\u{301} --> 👩‍🔬"), "a  👩‍🔬")
        XCTAssertEqual(prepared("a <!-- b\u{2028}c --> d\r\n<!-- e -->f"), "a  d\r\nf")
        XCTAssertEqual(prepared("```\n<!-- a -->\n```\na <!-- never closed"), "```\n<!-- a -->\n```\na <!-- never closed")
    }

    /// The words went, and the backslash stayed.
    func testAMarkerAfterABackslashOpensNoComment() {
        XCTAssertEqual(prepared("a \\<!-- b --> c <!-- d -->e"), "a \\<!-- b --> c e")
        XCTAssertEqual(prepared("a \\\\<!-- b -->c"), "a \\\\c", "The backslash is itself escaped.")
        XCTAssertEqual(ObsidianComments.rangesHidingText(inNoteText: "a \\<!-- b\nc --> d").intervals.count, 0)
    }

    func testTextInACommentIsNoFootnote() {
        let note = "---\ntitle: x\n---\nOne[^a] <!-- not[^b] --> two[^c]\n\n<!--\nold[^b]\n\n[^c]: Old\n-->\n\n[^a]: Alpha\n<!-- a comment -->\n[^b]: Beta\n[^c]: Gamma"
        XCTAssertEqual(Footnotes.listed(in: note).map(\.note.text), ["Alpha", "Gamma", "Beta"])
        XCTAssertEqual(Footnotes.referenceNumbers(in: note).map(\.number), [1, 2])
    }

    func testCommentsNeverClosedAreReadOnce() {
        for (words, repeated) in [("on one line", "<!-- some "), ("in code", "`<!--` some "), ("on lines", "a\n<!-- b\n"), ("in a paragraph", "a <!-- b\n"),
                                  ("closed, with a backtick each", "a <!-- it`s --> b ")] {
            ScalingChecks.assertScalesLinearly(smallSize: 2_000, largeSize: 8_000, "comments \(words)") { count in
                let text = String(repeating: repeated, count: count) + "<small>x</small>"
                _ = ReadingInlineHTML.prepared(text)
                _ = InlineHTMLStyleTags.found(in: text as NSString)
            }
        }
    }
}
