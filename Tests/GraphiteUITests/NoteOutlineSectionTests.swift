/**
 * File: NoteOutlineSectionTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The Outline panel folds a heading's nested headings, and Collapse All folds every heading that has some,
 *              as Obsidian's outline does (#409).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteUI

final class NoteOutlineSectionTests: XCTestCase {
    private let outline = NoteLinksInspector.outlineHeadings(in: """
        # Lecture
        ## Part A
        ### Detail
        ## Part B
        # Summary
        ### Deep without a level between
        ## Part A
        """)

    private func shownTexts(collapsing collapsed: Set<NoteLinksInspector.OutlineHeadingKey>) -> [String] {
        NoteLinksInspector.visibleOutlineHeadings(of: outline, collapsed: collapsed).map(\.heading.text)
    }

    private func key(_ text: String, occurrence: Int = 0) throws -> NoteLinksInspector.OutlineHeadingKey {
        try XCTUnwrap(outline.first { heading in heading.text == text && heading.occurrence == occurrence }).key
    }

    func testEveryHeadingIsShownUntilOneIsFoldedAndOnlyHeadingsWithDeeperOnesAfterThemHaveAChevron() {
        let rows = NoteLinksInspector.visibleOutlineHeadings(of: outline, collapsed: [])
        XCTAssertEqual(rows.map(\.heading.text), ["Lecture", "Part A", "Detail", "Part B", "Summary", "Deep without a level between", "Part A"])
        XCTAssertEqual(rows.map(\.hasNestedHeadings), [true, true, false, false, true, false, false])
    }

    func testAFoldedHeadingHidesTheHeadingsUnderItUpToTheNextAtItsLevelOrAbove() throws {
        XCTAssertEqual(shownTexts(collapsing: [try key("Part A")]), ["Lecture", "Part A", "Part B", "Summary", "Deep without a level between", "Part A"])
        XCTAssertEqual(shownTexts(collapsing: [try key("Lecture")]), ["Lecture", "Summary", "Deep without a level between", "Part A"])
        XCTAssertEqual(shownTexts(collapsing: [try key("Summary")]), ["Lecture", "Part A", "Detail", "Part B", "Summary"])
    }

    /// The second "Part A" is another heading: folding the first leaves it, as it is told apart by its occurrence.
    func testHeadingsThatReadTheSameFoldApart() throws {
        let rows = NoteLinksInspector.visibleOutlineHeadings(of: outline, collapsed: [try key("Part A")])
        XCTAssertEqual(rows.last?.heading.text, "Part A")
        XCTAssertEqual(rows.last?.heading.occurrence, 1)
    }

    /// The panel listed `**Bold**` and `[[Recipes|my recipes]]` as written, with the stars and the brackets.
    func testAHeadingIsListedWithoutItsMarkupAndStillReachedByIt() throws {
        let heading = try XCTUnwrap(NoteLinksInspector.outlineHeadings(in: "## **Bold** and [[Recipes|my recipes]]").first)
        XCTAssertEqual(heading.shownText, "Bold and my recipes")
        XCTAssertEqual(heading.text, "**Bold** and [[Recipes|my recipes]]", "Links and bookmarks name the heading as the note writes it.")
    }

    /// A heading without nested headings in the set folds nothing.
    func testFoldingAHeadingWithoutNestedHeadingsHidesNothing() throws {
        XCTAssertEqual(shownTexts(collapsing: [try key("Detail")]).count, outline.count)
    }

    func testCollapseAllFoldsEveryHeadingWithNestedHeadingsAndLeavesTheTopLevel() throws {
        let foldable = NoteLinksInspector.foldableOutlineHeadings(of: outline)
        XCTAssertEqual(foldable, [try key("Lecture"), try key("Part A"), try key("Summary")])
        XCTAssertEqual(shownTexts(collapsing: foldable), ["Lecture", "Summary"])
    }
}
