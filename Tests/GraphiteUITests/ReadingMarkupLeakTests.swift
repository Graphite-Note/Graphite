/**
 * File: ReadingMarkupLeakTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The reading view draws what a note's marks mean and shows none of them: highlights holding a link, a
 *              footnote or an equals sign, and the HTML tags Obsidian draws, with or without attributes (#412).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import SwiftUI
import Textual
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ReadingMarkupLeakTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "ReadingMarkupLeakVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathComponent(".index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault) // Best-effort removal of a temporary folder.
    }

    /// The text the reading view draws for a whole note, block by block, as it builds it.
    private func drawnNote(_ source: String) async throws -> [AttributedString] {
        let build = try await ReadingViewBuilder().build(source: source, note: try VaultPath("Note.md"), root: vault, index: index,
                                                         configuration: ReadingConfiguration())
        var drawn: [AttributedString] = []
        for block in build.blocks {
            if case .markdown(_, let text) = block {
                drawn.append(try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: text))
            }
        }
        return drawn
    }

    private func drawnText(_ markdown: String) throws -> AttributedString {
        let text = ReadingBlockText.readingText(markdown, colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: true)
        return try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: text)
    }

    /// The text drawn on a highlight's background.
    private func highlighted(_ text: AttributedString) -> String {
        var highlightedText = ""
        for run in text.runs where run[RoundedRunBackgroundAttribute.self] != nil {
            highlightedText += String(text[run.range].characters)
        }
        return highlightedText
    }

    // MARK: Highlights

    /// The reading view writes a link's address, `graphite://open?target=…`, before it marks highlights, and a footnote's,
    /// `…?footnote=1`; the `=` in them ended the highlight's text, so its `==` showed on both sides.
    func testAHighlightHoldingALinkOrAFootnoteShowsNoEqualsSigns() async throws {
        let blocks = try await drawnNote("==see [[Other]] and [web](https://example.com/?a=b) x[^1]==\n\n[^1]: A note.\n")
        let paragraph = try XCTUnwrap(blocks.first)
        let characters = String(paragraph.characters)
        XCTAssertFalse(characters.contains("=="), characters)
        XCTAssertTrue(highlighted(paragraph).contains("Other"), "The link is inside the highlight: \(highlighted(paragraph)).")
        XCTAssertTrue(paragraph.runs.contains { run in run.link != nil && String(paragraph[run.range].characters) == "Other" }, "And still a link.")
    }

    /// A single `=` is text inside a highlight, as in Obsidian; two in a row still end it.
    func testAnEqualsSignInsideAHighlightIsText() {
        let start = String(ReadingMarkers.highlightStartMarker)
        let end = String(ReadingMarkers.highlightEndMarker)
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "==F = ma== and ==a=b=="), "\(start)F = ma\(end) and \(start)a=b\(end)")
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "x == y and y == z"), "x == y and y == z", "Spaced comparisons are no highlight.")
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "==a== `==b==`"), "\(start)a\(end) `==b==`")
    }

    // MARK: HTML

    /// Tags with attributes, `<code>`, `<strike>`, `<ins>` and a web link were printed as written.
    func testTheHTMLTagsObsidianDrawsAreDrawnWithOrWithoutAttributes() throws {
        let styled = try drawnText(#"A <b class="key">bold</b>, <i style="x">slanted</i>, <mark style="background:#ff0">marked</mark> and <strike>gone</strike> word."#)
        let characters = String(styled.characters)
        XCTAssertFalse(characters.contains("<"), characters)
        XCTAssertEqual(characters, "A bold, slanted, marked and gone word.")
        XCTAssertTrue(styled.runs.contains { run in
            String(styled[run.range].characters) == "bold" && run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
        })
        XCTAssertTrue(styled.runs.contains { run in
            String(styled[run.range].characters) == "gone" && run.inlinePresentationIntent?.contains(.strikethrough) == true
        })
        XCTAssertEqual(highlighted(styled), "marked")

        let code = try drawnText("Run <code>make all</code> and <ins>sign</ins>.")
        XCTAssertEqual(String(code.characters), "Run make all and sign.")
        XCTAssertTrue(code.runs.contains { run in String(code[run.range].characters) == "make all" && run.inlinePresentationIntent?.contains(.code) == true })
        XCTAssertEqual(code.runs.filter { run in run.underlineStyle == .single }.map { run in String(code[run.range].characters) }, ["sign"])

        let link = try drawnText(#"Read <a href="https://example.com/docs?a=1" target="_blank">the docs</a> first."#)
        XCTAssertEqual(String(link.characters), "Read the docs first.")
        let address = link.runs.compactMap { run in run.link }.first
        XCTAssertEqual(address?.absoluteString, "https://example.com/docs?a=1")
    }

    /// A tag whose name only starts like one of those (`<span>`, `<summary>`) is not taken for it, and code keeps its tags.
    func testOnlyWholeTagNamesAreTakenAndCodeKeepsItsTags() throws {
        let start = ReadingInlineHTML.prepared("<summary>Sum</summary> `<b>code</b>`")
        XCTAssertTrue(start.contains("<summary>Sum</summary>"), start)
        XCTAssertTrue(start.contains("`<b>code</b>`"), start)
    }
}
