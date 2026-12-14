/**
 * File: ReadingHeadingSpacingTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The reading view's space around headings is Obsidian's: 2.5 text sizes above a heading after a paragraph
 *              or callout, one text size above a heading under another heading and under every heading, and nothing above
 *              the note's first block.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteUI

/// Measured 2026-12-12 with 17 pt text, the reading view left 17 points above a heading after a callout and 14 under a
/// heading, where Obsidian leaves 40 and 16 at 16 px text (Docs/Mac-UX-todo.md section 13).
final class ReadingHeadingSpacingTests: XCTestCase {
    private let spacing = ReadingHeadingSpacing(blockSpacing: 14)

    func testAHeadingAfterACalloutOrAParagraphHasTwoAndAHalfTextSizesAbove() {
        let blocks: [RenderedBlock] = [
            .heading(id: 1, level: 1, text: "Fourier Series", anchor: nil),
            .markdown(id: 2, text: "A periodic signal."),
            .callout(id: 3, type: "tip", title: "Key idea", folding: .notFoldable, body: []),
            .heading(id: 4, level: 2, text: "Synthesis", anchor: nil),
            .markdown(id: 5, text: "The synthesis equation."),
            .heading(id: 6, level: 2, text: "Properties", anchor: nil),
        ]
        let padding = spacing.extraPadding(around: blocks, textSize: 16)
        XCTAssertEqual(padding[blocks[0].id], ReadingHeadingSpacing.Padding(top: 0, bottom: 2), "The first block: nothing above it")
        // 14 points of the stack and 26 of padding: Obsidian's 40 px at 16 px text.
        XCTAssertEqual(padding[blocks[3].id], ReadingHeadingSpacing.Padding(top: 26, bottom: 2), "After a callout")
        XCTAssertEqual(padding[blocks[5].id], ReadingHeadingSpacing.Padding(top: 26, bottom: 2), "After a paragraph")
        XCTAssertNil(padding[blocks[1].id], "A paragraph keeps the stack's gap")
        XCTAssertNil(padding[blocks[2].id], "A callout keeps the stack's gap")
    }

    func testAHeadingUnderAHeadingHasOneTextSizeAbove() {
        let blocks: [RenderedBlock] = [
            .markdown(id: 1, text: "Intro."),
            .heading(id: 2, level: 2, text: "Chapter", anchor: nil),
            .heading(id: 3, level: 3, text: "Section", anchor: nil),
        ]
        let padding = spacing.extraPadding(around: blocks, textSize: 17)
        XCTAssertEqual(padding[blocks[2].id]?.top, 0, "The heading above already leaves one text size under it")
        XCTAssertEqual(padding[blocks[1].id]?.bottom, 3)
        XCTAssertEqual(padding[blocks[1].id]?.top ?? 0, 28.5, accuracy: 0.001)
    }

    /// The properties stand above the text: a heading under them is the text's first block, where it had 2.5 text sizes
    /// above it and stood about 60 points under Add Property (seen 2026-12-14).
    func testAHeadingUnderThePropertiesHasNothingAbove() {
        let blocks: [RenderedBlock] = [.properties([], hiddenKeys: []), .heading(id: 2, level: 1, text: "Week 1", anchor: nil)]
        let padding = spacing.extraPadding(around: blocks, textSize: 16)
        XCTAssertEqual(padding[blocks[1].id], ReadingHeadingSpacing.Padding(top: 0, bottom: 2))
    }

    func testSmallTextNeverGetsNegativePadding() {
        let blocks: [RenderedBlock] = [.markdown(id: 1, text: "Text."), .heading(id: 2, level: 2, text: "Heading", anchor: nil)]
        let padding = spacing.extraPadding(around: blocks, textSize: 4)
        XCTAssertEqual(padding[blocks[1].id], ReadingHeadingSpacing.Padding(top: 0, bottom: 0))
    }
}
