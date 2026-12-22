/**
 * File: ReadableExcerptTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Search excerpts as text to read, as the phone's backlinks list draws them: links as link text, no
 *              Markdown markers or table pipes, the matched words still marked.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class ReadableExcerptTests: XCTestCase {
    /// The readable excerpt of `excerpt` with `marked` marked, and the marked text after.
    private func readable(_ excerpt: String, marking marked: String) -> (text: String, marked: [String]) {
        let range = (excerpt as NSString).range(of: marked)
        let match = SearchMatch(excerpt: excerpt, highlightedRanges: [range.location..<(range.location + range.length)], location: 40, length: 3)
        let result = match.readableExcerpt()
        XCTAssertEqual(result.location, 40)
        XCTAssertEqual(result.length, 3)
        let text = result.excerpt as NSString
        return (result.excerpt, result.highlightedRanges.map { range in text.substring(with: NSRange(range)) })
    }

    func testWikiLinksReadAsTheirText() {
        XCTAssertEqual(readable("See [[Recipes]] for more", marking: "Recipes").text, "See Recipes for more")
        XCTAssertEqual(readable("See [[Recipes]] for more", marking: "Recipes").marked, ["Recipes"])
        XCTAssertEqual(readable("Try [[Cooking/Recipes.md|my recipes]] today", marking: "today").text, "Try my recipes today")
        XCTAssertEqual(readable("Go to [[Recipes#Pasta]] now", marking: "now").text, "Go to Recipes > Pasta now")
        XCTAssertEqual(readable("Go to [[Recipes#Pasta]] now", marking: "now").marked, ["now"], "Marks after a link move with the text.")
        XCTAssertEqual(readable("![[Plate.png]] and more", marking: "more").text, "Plate and more")
    }

    /// Seen 2026-12-21: a search for "sampling" marked "this related note" in this line, words that do not match.
    func testAMatchInALinksHiddenTargetShowsTheTargetAndNeverMarksTheAlias() {
        let hiddenTarget = readable("See [[Sampling theorem|this related note]] too", marking: "Sampling")
        XCTAssertEqual(hiddenTarget.text, "See this related note (Sampling theorem) too")
        XCTAssertEqual(hiddenTarget.marked, ["Sampling"])
        let hiddenFolder = readable("Try [[Cooking/Recipes.md|my recipes]] today", marking: "Cooking")
        XCTAssertEqual(hiddenFolder.text, "Try my recipes (Cooking/Recipes.md) today")
        XCTAssertEqual(hiddenFolder.marked, ["Cooking"])
        let hiddenHeading = readable("See [[Signals#Aliasing|here]].", marking: "Aliasing")
        XCTAssertEqual(hiddenHeading.text, "See here (Signals > Aliasing).")
        XCTAssertEqual(hiddenHeading.marked, ["Aliasing"])
        let hiddenAddress = readable("A [good read](Recipes.md) here", marking: "Recipes")
        XCTAssertEqual(hiddenAddress.text, "A good read (Recipes.md) here")
        XCTAssertEqual(hiddenAddress.marked, ["Recipes"])
    }

    /// A table's cell writes the pipe before a link's alias as `\|` (HUNT-846).
    func testALinkInATableCellLosesTheBackslashOfItsPipe() {
        let hiddenTarget = readable(#"| See [[Optics\|light]] | 3 |"#, marking: "Optics")
        XCTAssertEqual(hiddenTarget.text, "See light (Optics)  ·  3")
        XCTAssertEqual(hiddenTarget.marked, ["Optics"])
        XCTAssertEqual(readable(#"| [[Signals#Aliasing\|here]] | 3 |"#, marking: "Aliasing").text, "here (Signals > Aliasing)  ·  3")
        XCTAssertEqual(readable(#"| ![[Optics\|360]] | 3 |"#, marking: "3").text, "Optics  ·  3")
    }

    func testAMatchInAFolderALinkLeavesOutShowsTheTargetAsWritten() {
        let result = readable("Try [[Cooking/Recipes]] today", marking: "Cooking")
        XCTAssertEqual(result.text, "Try Cooking/Recipes today")
        XCTAssertEqual(result.marked, ["Cooking"])
    }

    func testAMatchInsideALinksTextMarksOnlyItsWords() {
        XCTAssertEqual(readable("Try [[Cooking|my recipes]] today", marking: "recipes").text, "Try my recipes today")
        XCTAssertEqual(readable("Try [[Cooking|my recipes]] today", marking: "recipes").marked, ["recipes"])
        XCTAssertEqual(readable("Try [[Sampling theorem]] today", marking: "theorem").marked, ["theorem"])
        XCTAssertEqual(readable("See [[Signals#Sampling theorem]]", marking: "theorem").marked, ["theorem"])
        XCTAssertEqual(readable("A [good read](Recipes.md) here", marking: "read").marked, ["read"])
    }

    func testALinkWhoseTextAlreadyShowsAMatchStaysShort() {
        let match = SearchMatch(excerpt: "[[Sampling|sampling]]", highlightedRanges: [2..<10, 11..<19], location: 0, length: 8)
        XCTAssertEqual(match.readableExcerpt().excerpt, "sampling")
        XCTAssertEqual(match.readableExcerpt().highlightedRanges, [0..<8])
    }

    /// The backlinks mark the whole link, whose text then is all marked.
    func testAMarkOverAWholeLinkMarksAllOfItsTextAndShowsNoTarget() {
        let result = readable("See [[Cooking/Recipes.md|my recipes]] today", marking: "[[Cooking/Recipes.md|my recipes]]")
        XCTAssertEqual(result.text, "See my recipes today")
        XCTAssertEqual(result.marked, ["my recipes"])
        XCTAssertEqual(readable("See [[Recipes#Pasta]] today", marking: "[[Recipes#Pasta]]").marked, ["Recipes > Pasta"])
    }

    /// The words a search finds, through the excerpt the sidebar shows.
    func testASearchForAWordInALinksTargetMarksThatWordInTheLineShown() throws {
        let expression = try XCTUnwrap(SearchQueryParser.parse("sampling"))
        let found = SearchExcerpts.matches(of: expression, in: "Read [[Sampling theorem|this related note]] first.\n", limit: 5)
        let shown = try XCTUnwrap(found.matches.first).readableExcerpt()
        XCTAssertEqual(shown.excerpt, "Read this related note (Sampling theorem) first.")
        XCTAssertEqual(shown.highlightedRanges.map { range in (shown.excerpt as NSString).substring(with: NSRange(range)) }, ["Sampling"])
    }

    func testMarkdownLinksTablesAndMarkersAreGone() {
        XCTAssertEqual(readable("A [good recipe](Recipes.md) here", marking: "here").text, "A good recipe here")
        XCTAssertEqual(readable("| Pasta | [[Recipes]] | 20 min |", marking: "Recipes").text, "Pasta  ·  Recipes  ·  20 min")
        XCTAssertEqual(readable("| Pasta | [[Recipes]] | 20 min |", marking: "Recipes").marked, ["Recipes"])
        XCTAssertEqual(readable("- [ ] Buy **fresh** basil for [[Recipes]]", marking: "basil").text, "Buy fresh basil for Recipes")
        XCTAssertEqual(readable("- [ ] Buy **fresh** basil for [[Recipes]]", marking: "basil").marked, ["basil"])
        XCTAssertEqual(readable("## Notes on `pasta` and ==sauce==", marking: "sauce").text, "Notes on pasta and sauce")
        XCTAssertEqual(readable("> quoted [[Recipes]]", marking: "quoted").text, "quoted Recipes")
    }

    /// `\|` is a pipe in a cell's text, not the end of the cell (HUNT-880).
    func testAnEscapedPipeIsAPipeAndEndsNoCell() {
        let result = readable(#"| P(A \| B) | posterior |"#, marking: "posterior")
        XCTAssertEqual(result.text, "P(A | B)  ·  posterior")
        XCTAssertEqual(result.marked, ["posterior"])
        XCTAssertEqual(readable(#"| Cut in \|"#, marking: "Cut").text, "Cut in |")
    }

    func testAnExcerptCutInsideALinkLosesTheStrayBrackets() {
        XCTAssertEqual(readable("…ecipes]] and [[Pasta", marking: "and").text, "…ecipes and Pasta")
        XCTAssertEqual(readable("…ecipes]] and [[Pasta", marking: "and").marked, ["and"])
    }

    /// Search results on the iPad and the iPhone showed `cover: "[[Pancakes.png]]"` and `![[Pancakes.png|360]]` around
    /// the match (second persona review, 2026-12-11).
    func testAPicturesSizeReadsAsItsNameAndAPropertysQuotesAreGone() {
        XCTAssertEqual(readable("![[Pancakes.png|360]] Fluffy pancakes", marking: "pancakes").text, "Pancakes Fluffy pancakes")
        XCTAssertEqual(readable("![[Pancakes.png|360x200]] Fluffy pancakes", marking: "Fluffy").marked, ["Fluffy"])
        XCTAssertEqual(readable("See [[Pancakes|2]] times", marking: "times").text, "See 2 times", "A link's alias is kept, numbers or not.")
        XCTAssertEqual(readable("cover: \"[[Pancakes.png]]\"", marking: "Pancakes").text, "cover: Pancakes")
        XCTAssertEqual(readable("cover: \"[[Pancakes.png]]\"", marking: "Pancakes").marked, ["Pancakes"])
        XCTAssertEqual(readable("source: \"Grandma's pancakes\"", marking: "pancakes").text, "source: Grandma's pancakes")
        XCTAssertEqual(readable("She said \"pancakes\" twice", marking: "pancakes").text, "She said \"pancakes\" twice",
                       "Quotes in a sentence stay.")
    }

    func testPlainTextIsLeftAsItIs() {
        let match = SearchMatch(excerpt: "Plain words about pasta", highlightedRanges: [18..<23], location: 0, length: 5)
        XCTAssertEqual(match.readableExcerpt(), match)
    }

    func testInlineMathShowsItsSourceWithoutTheDollarSigns() {
        XCTAssertEqual(readable("Nyquist: $f_s/2$ is the limit", marking: "limit").text, "Nyquist: f_s/2 is the limit")
        XCTAssertEqual(readable("Nyquist: $f_s/2$ is the limit", marking: "limit").marked, ["limit"], "Marks after the formula move with the text.")
        XCTAssertEqual(readable("The sum $\\sum_{k=0}^{n} a_k$ and $x^2$", marking: "and").text, "The sum \\sum_{k=0}^{n} a_k and x^2")
    }

    func testAWordMarkedInsideMathMarksTheWholeFormula() {
        let result = readable("Take $f_s/2$ here", marking: "f_s")
        XCTAssertEqual(result.text, "Take f_s/2 here")
        XCTAssertEqual(result.marked, ["f_s/2"])
    }

    func testDisplayMathOnOneLineAndMathWithPipesKeepTheirSource() {
        XCTAssertEqual(readable("$$E = mc^2$$ in a line", marking: "line").text, "E = mc^2 in a line")
        XCTAssertEqual(readable("| $|x|$ | b |", marking: "b").text, "|x|  ·  b")
    }

    func testDollarSignsThatAreNoMathStay() {
        XCTAssertEqual(readable("It costs $5 and $10 today", marking: "today").text, "It costs $5 and $10 today")
        XCTAssertEqual(readable("A lone $ stays", marking: "stays").text, "A lone $ stays")
        XCTAssertEqual(readable("Spaced $ a $ stays", marking: "stays").text, "Spaced $ a $ stays")
    }
}
