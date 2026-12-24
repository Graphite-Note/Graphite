/**
 * File: NoteOutlineSectionTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The Outline panel folds a heading's nested headings, and Collapse All folds every heading that has some,
 *              as Obsidian's outline does (#409).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

    /// A heading's formulas are drawn and its markup is gone; the rest is text, a price and a number at its start too,
    /// which Markdown reads as a list.
    @MainActor func testAHeadingsFormulasAreDrawnAndItsMarkupIsGone() throws {
        for (markdown, words, formulas) in [
            (#"## **Bold** and $\mathbb{N}$"#, ["Bold and "], [#"$\mathbb{N}$"#]),
            (#"## 1. Nombres ($\mathbb{N}$) *a* $5"#, ["1. Nombres (", ") a $5"], [#"$\mathbb{N}$"#]),
            (#"## ==Light $x$== and `$y$`"#, ["Light ", " and $y$"], ["$x$"]),
            ("## Costs $5", ["Costs $5"], []),
            (#"## Costs \$5 or $6"#, ["Costs $5 or $6"], []),
        ] {
            let parts = try XCTUnwrap(NoteLinksInspector.outlineHeadings(in: markdown).first).shownParts
            let heading = try OutlineHeadingParser(parts: parts).attributedString(for: "")
            XCTAssertEqual(heading.runs.compactMap { run in run.textual.attachment?.description }, formulas, markdown)
            let runsOfWords = heading.runs.filter { run in run.textual.attachment == nil }.map { run in String(heading[run.range].characters) }
            XCTAssertEqual(runsOfWords, words, markdown)
        }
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
