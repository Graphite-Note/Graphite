/**
 * File: NoteRotorItemsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The headings and links VoiceOver's rotors move between in a note, and the step from one to the next.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
@testable import GraphiteUI

final class NoteRotorItemsTests: XCTestCase {
    private static let note = """
    ---
    # a comment line of the frontmatter
    ---
    # First

    Text with a [[Target|link]] and [site](https://example.com/a) and https://example.org/bare here.

    ```
    # not a heading in code
    [[Not a link]]
    ```

    ## Second `[[code link]]`

    #

    ![[Embedded.png]] and ![pic](x.png)

    - [[Last]]
    ### Third
    """

    private let source = NoteRotorItemsTests.note as NSString

    private func texts(_ ranges: [NSRange]) -> [String] { ranges.map { range in source.substring(with: range) } }

    func testHeadingsAreTheLinesWithTextOutsideCodeAndFrontmatter() {
        XCTAssertEqual(texts(NoteRotorItems.headingRanges(in: source)), ["# First", "## Second `[[code link]]`", "### Third"])
    }

    func testLinksAreTheWikilinksMarkdownLinksAndBareAddressesOutsideCode() {
        XCTAssertEqual(texts(NoteRotorItems.linkRanges(in: source)),
                       ["[[Target|link]]", "[site](https://example.com/a)", "https://example.org/bare", "[[Last]]"])
    }

    func testAnEmbedIsNotALink() {
        let found = texts(NoteRotorItems.linkRanges(in: source))
        XCTAssertFalse(found.contains { text in text.contains("Embedded") || text.contains("x.png") })
    }

    func testANoteWithNoHeadingsOrLinksHasNone() {
        let plain = "Just words.\n\nMore words.\n" as NSString
        XCTAssertTrue(NoteRotorItems.headingRanges(in: plain).isEmpty)
        XCTAssertTrue(NoteRotorItems.linkRanges(in: plain).isEmpty)
        XCTAssertTrue(NoteRotorItems.headingRanges(in: "" as NSString).isEmpty)
    }

    func testTheRotorStepsForwardAndBackFromTheItemItIsOn() {
        let headings = NoteRotorItems.headingRanges(in: source)
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: nil, forward: true), headings.first, "From nowhere, forward starts at the first.")
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: nil, forward: false), headings.last, "From nowhere, back starts at the last.")
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: headings[0], forward: true), headings[1])
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: headings[1], forward: false), headings[0])
        XCTAssertNil(NoteRotorItems.range(in: headings, from: headings[2], forward: true), "Past the last heading there is none.")
        XCTAssertNil(NoteRotorItems.range(in: headings, from: headings[0], forward: false))
    }

    func testTheRotorStepsFromTheCursorBetweenTwoItems() {
        let headings = NoteRotorItems.headingRanges(in: source)
        let cursorInTheFirstSection = NSRange(location: headings[0].location + 40, length: 0)
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: cursorInTheFirstSection, forward: true), headings[1])
        XCTAssertEqual(NoteRotorItems.range(in: headings, from: cursorInTheFirstSection, forward: false), headings[0])
    }
}
