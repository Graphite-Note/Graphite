/**
 * File: ReadingMarkupLeakTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The reading view draws what a note's marks mean and shows none of them: highlights holding a link, a
 *              footnote or an equals sign or going on over a paragraph's lines, bold and italic beside punctuation, and
 *              the HTML tags Obsidian draws, with or without attributes (#412).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

    /// Obsidian's reading view reads a paragraph's lines as one text, so a highlight goes on over them; the reading view
    /// marked highlights line by line and showed the `==` of one across lines. A blank line, a heading, a new list item
    /// or a table row still ends it.
    func testAHighlightGoesOnOverTheLinesOfItsParagraph() throws {
        let start = String(ReadingMarkers.highlightStartMarker)
        let end = String(ReadingMarkers.highlightEndMarker)
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "==first\nsecond== after"), "\(start)first\nsecond\(end) after")
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "> ==quoted\n> line=="), "> \(start)quoted\n> line\(end)")
        XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: "- ==item\n  goes on=="), "- \(start)item\n  goes on\(end)")
        for separate in ["==a\n\nb==", "- ==a\n- b==", "# ==a\nb==", "| ==a | x |\n| b== | y |", "```\n==a\n```\nb=="] {
            XCTAssertEqual(ReadingInlineMarking.markingHighlights(in: separate), separate, separate)
        }

        let drawn = try drawnText("Before ==first line\nsecond line== after.")
        XCTAssertFalse(String(drawn.characters).contains("="), String(drawn.characters))
        XCTAssertTrue(highlighted(drawn).hasPrefix("first line"), highlighted(drawn))
        XCTAssertTrue(highlighted(drawn).hasSuffix("second line"), highlighted(drawn))
    }

    // MARK: Bold and italic beside punctuation

    /// Obsidian's reading view closes `**` at the next `**`; CommonMark does not close it between punctuation and a
    /// letter (`**Note:**text`), nor open it between a letter and punctuation (`a**(b)**c`), and the asterisks showed.
    func testBoldAndItalicBesidePunctuationAreDrawnAsInObsidian() throws {
        let drawn = try drawnText("**Note:**text, a**(b)**c, *Tip:*here, __Warning!__now and ==**Mark:**==x.")
        XCTAssertEqual(String(drawn.characters), "Note:text, a(b)c, Tip:here, Warning!now and Mark:x.")
        func isDrawn(_ text: String, _ intent: InlinePresentationIntent) -> Bool {
            drawn.runs.contains { run in String(drawn[run.range].characters) == text && run.inlinePresentationIntent?.contains(intent) == true }
        }
        for bold in ["Note:", "(b)", "Warning!", "Mark:"] { XCTAssertTrue(isDrawn(bold, .stronglyEmphasized), bold) }
        XCTAssertTrue(isDrawn("Tip:", .emphasized))
        XCTAssertFalse(drawn.runs.contains { run in
            String(drawn[run.range].characters).contains("text") && run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
        }, "Only the text between the asterisks is bold.")
    }

    /// A join goes only beside a delimiter CommonMark would leave as text, never into code, a link's address or an
    /// escaped asterisk, and not between letters (`a__b__c`, `snake_case`), which Obsidian does not read as bold either.
    func testJoinsGoOnlyBesideDelimitersAgainstPunctuation() {
        let join = String(ReadingMarkers.emphasisJoinMarker)
        XCTAssertEqual(ReadingEmphasisDelimiters.joiningAtPunctuation(in: "**Note:**text"), "**Note:**\(join)text")
        XCTAssertEqual(ReadingEmphasisDelimiters.joiningAtPunctuation(in: "a**(b)**c"), "a\(join)**(b)**\(join)c")
        let untouched = ["`**Note:**text`", "[x](https://a.b/**c:**d)", #"\*\*Note:\*\*text"#, "**bold** text", "2 * 3 * 4", "* item",
                         "snake_case_name", "a__b__c", "***Note:***text", "```\n**Note:**text\n```"]
        for text in untouched { XCTAssertEqual(ReadingEmphasisDelimiters.joiningAtPunctuation(in: text), text, text) }
    }

    /// Foundation read `^[text](address)` as text with attributes of its own, could not read the address as such, and gave
    /// no text at all: the whole paragraph, table or list was missing.
    func testACaretBeforeALinkDoesNotTakeTheTextAway() async throws {
        for (source, text) in [("before ^[](https://example.com) after", "before ^ after"),
                               ("before ^[a [b [c [d]]]](https://example.com) after `^[x](y)`", "before ^a [b [c [d]]] after ^[x](y)"),
                               ("- item\n- before ^[two\nlines](https://example.com)", "itembefore ^twolines")] {
            let blocks = try await drawnNote(source)
            let characters = blocks.map { block in String(block.characters) }.joined()
            XCTAssertEqual(characters.filter { character in !character.isNewline }, text)
            XCTAssertTrue(source.contains("[]") || blocks.contains { block in block.runs.contains { run in run.link != nil } }, "And still a link: \(source)")
        }
    }

    /// The parser strikes text through between two single tildes too; Obsidian and Live Preview do so only between two `~~`.
    func testATildeThatStandsAloneIsText() throws {
        for (source, text) in [("H~2~O and ~~gone~~ ~5~ km", "H~2~O and gone ~5~ km"), ("[a](https://a.b/~c~) `~d~` \\~e~", "a ~d~ ~e~"),
                               ("https://a.b/~c/~d~ ~~e~f~~", "https://a.b/~c/~d~ e~f"), ("x\n\n    ~code~\n\n~y~", "x~code~\n~y~")] {
            let drawn = try drawnText(source)
            XCTAssertEqual(String(drawn.characters), text)
            for run in drawn.runs where run.inlinePresentationIntent?.contains(.strikethrough) == true {
                XCTAssertTrue(["gone", "e~f"].contains(String(drawn[run.range].characters)), source)
            }
        }
    }

    // MARK: HTML

    /// `\<b>` came out as `\*`, a span lost its tag but not its backslash, and a closing tag with nothing to close as `**`.
    func testATagAfterABackslashIsText() throws {
        for (source, text) in [(#"Write \<b>word\</b> for <b>bold</b>."#, "Write <b>word</b> for bold."),
                               (#"\<span style="color:red">red\</span> \<mark>x\</mark> \<sub>1\</sub>"#, #"<span style="color:red">red</span> <mark>x</mark> <sub>1</sub>"#),
                               (#"\<i>a</i> b</b> \\<b>c</b>"#, #"<i>a b \c"#)] {
            XCTAssertEqual(String(try drawnText(source).characters), text)
        }
    }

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
