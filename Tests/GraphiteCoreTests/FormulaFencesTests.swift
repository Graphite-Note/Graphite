/**
 * File: FormulaFencesTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A line inside a `$$` formula that looks like a code fence opens no code.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class FormulaFencesTests: XCTestCase {
    private static let textBelow = "\n\nSee [[Link]], [w](a.md) and word #tag <span style=\"color:red\">red</span> %%hidden%% f[^1]\n\n# Heading\n\ntext\n\n[^1]: foot"

    /// `~~~x` starts a row of a formula with three spaces. All of the note below it was code: its links, tags and headings were
    /// missing from the index, and its colors, comments, footnotes and folds from the page.
    func testAFenceInAFormulaMakesNoCodeOfTheTextBelowIt() throws {
        for formula in ["$$\n~~~x &= 1\n$$", "$$\n~~~\ny\n$$", "$$\n```\ny\n$$", "> $$\n> ~~~x\n> $$", "- a\n  $$\n  ~~~x\n  $$", "words $$\n- ~~~x\n$$",
                        "$$\r\n~~~x\r\n$$"] {
            let note = formula + Self.textBelow, text = note as NSString
            XCTAssertEqual(MarkdownCodeRanges.ranges(in: text), [], formula)
            let semantics = try MarkdownSemantics.parse(note)
            XCTAssertEqual(semantics.links.map(\.target), ["Link", "a.md"], formula)
            XCTAssertEqual(semantics.links.map { link in text.substring(with: link.range) }, ["[[Link]]", "[w](a.md)"], formula)
            XCTAssertEqual(semantics.tags, ["tag"], formula)
            XCTAssertEqual(semantics.headings, ["Heading"], formula)
            XCTAssertEqual(HTMLColorSpans.spans(in: text).count, 1, formula)
            XCTAssertEqual(ObsidianComments.commentRanges(in: note).map(text.substring), ["%%hidden%%"], formula)
            XCTAssertEqual(Footnotes.listed(in: note).map(\.note.text), ["foot"], formula)
            XCTAssertEqual(Mentions.unlinkedMentions(of: ["word"], in: note).map(text.substring), ["word"], formula)
            XCTAssertTrue(NoteFolding.regions(in: note).contains { region in region.kind == .heading(level: 1) }, formula)
            XCTAssertNotNil(LinkCompletion.context(in: note + "\n\n[[Li" as NSString, cursor: text.length + 6), formula)
        }
    }

    /// `1. $$` opens a formula in a list item, which a line of `~~~` in it took for code, as far as the end of the note.
    func testAFenceInAFormulaThatStartsAfterAListMarkerMakesNoCodeOfTheTextBelowIt() throws {
        for formula in ["1. $$\n   ~~~x &= 1\n   $$", "- $$\n  ~~~\n  $$", "> 1. $$\n>    ~~~x\n>    $$", "- [ ] $$\n      ~~~x\n\n      $$"] {
            let note = formula + Self.textBelow, text = note as NSString
            XCTAssertEqual(MarkdownCodeRanges.ranges(in: text), [], formula)
            let semantics = try MarkdownSemantics.parse(note)
            XCTAssertEqual(semantics.links.map(\.target), ["Link", "a.md"], formula)
            XCTAssertEqual(semantics.tags, ["tag"], formula)
        }
        // A line left of the item's text ends the item, and its formula with it.
        let code = "```\n[[Code]]\n```"
        XCTAssertEqual(MarkdownCodeRanges.ranges(in: "- $$\n\(code)\n$$" as NSString).isEmpty, false)
    }

    func testANotesPreviewShowsTheTextBelowAndEveryWordAsWritten() {
        let summary = NotePreviewSummary.summary(ofPrefix: "> $$\n> ~~~x\n> $$\n\n$$\n~~~\n$$\n\ntext", isWholeFile: true)
        XCTAssertEqual(summary.blocks.last, NotePreviewSummary.Block.paragraph(AttributedString("text")))
        XCTAssertTrue(summary.blocks.contains(.quote(AttributedString("~~~x"))), String(describing: summary.blocks))
    }

    /// Whether a note may hold such a line is asked of its bytes first: what stands above the formula was taken for a fence
    /// that never ends, or for one that is not.
    func testAFenceInAFormulaIsFoundBelowOtherCode() throws {
        for above in ["```code``` and text", "- ```\n  c\n  ```", "> ```\n> c", "```\nc\n```"] {
            let note = above + "\n\n$$\n~~~x\n$$\n\n[[Link]]"
            XCTAssertEqual(try MarkdownSemantics.parse(note).links.map(\.target), ["Link"], above)
        }
    }

    func testCodeStaysCodeUnderAFormulaAndUnderOneNeverClosed() throws {
        let code = "```\n[[Code]]\n~~~\n```"
        for note in ["$$\n~~~x\n$$\n\n" + code + "\n[[Link]]", "$$\nx\n$$\n" + code, "$$ never closed\n\n" + code, "`$$`\n" + code, "\\$$\n" + code, "~~~\n$$\n~~~\n" + code] {
            let ranges = MarkdownCodeRanges.ranges(in: note as NSString).map((note as NSString).substring)
            XCTAssertTrue(ranges.contains { range in range.hasPrefix(code) || range.hasSuffix(code + "\n") || range.hasSuffix(code) }, note)
            XCTAssertFalse(try MarkdownSemantics.parse(note).links.contains { link in link.target == "Code" }, note)
        }
    }

    func testEveryPlaceInTheTextStaysAPlaceInIt() {
        let note = "é 👩‍🔬\n$$\n~~~~é &= كتاب ``` `a` ~~\r\n$$ x\n\n~~~\n~~~\n"
        let hidden = FormulaFences.hidden(in: note)
        XCTAssertEqual(hidden, "é 👩‍🔬\n$$\nxxxxé &= كتاب xxx `a` ~~\r\n$$ x\n\n~~~\n~~~\n")
        XCTAssertEqual(hidden.utf8.count, note.utf8.count)
    }

    func testTheTimeGrowsWithTheTextAlone() {
        for repeated in ["$$\n~~~x\n$$\n\n", "$$ `$$`\n~~~\n", "> $$\n\n~~~\n~~~\n", "$$\nx\n$$\n```\n$$\n```\n"] {
            ScalingChecks.assertScalesLinearly(smallSize: 2_000, largeSize: 8_000, repeated) { count in
                _ = FormulaFences.hidden(in: String(repeating: repeated, count: count))
            }
        }
    }
}
