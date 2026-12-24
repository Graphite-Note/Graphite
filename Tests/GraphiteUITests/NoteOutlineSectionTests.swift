/**
 * File: NoteOutlineSectionTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The Outline panel folds a heading's nested headings, and Collapse All folds every heading that has some,
 *              as Obsidian's outline does (#409).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import Textual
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

    /// Only a heading's formulas are drawn: the rest is text, a number at its start too, which Markdown reads as a list.
    @MainActor func testAHeadingsFormulasAreDrawnAndTheRestIsAsWritten() throws {
        let heading = try OutlineHeadingParser().attributedString(for: #"1. Nombres ($\mathbb{N}$) *a* $5"#)
        XCTAssertEqual(heading.runs.compactMap { run in run.textual.attachment?.description }, [#"$\mathbb{N}$"#])
        XCTAssertTrue(String(heading.characters).hasPrefix("1. Nombres ("))
        XCTAssertTrue(String(heading.characters).hasSuffix(") *a* $5"))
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
