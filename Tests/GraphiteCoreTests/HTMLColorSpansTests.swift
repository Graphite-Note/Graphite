/**
 * File: HTMLColorSpansTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Inline HTML colour spans, as the Notion importer writes Notion's colours, are found, marked for the reading
 *              view, recoloured and removed, and spans in code stay text.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class HTMLColorSpansTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testColourAndBackgroundSpansAreFoundWithTheirText() {
        let text = "A <span style=\"color:#E03E3E\">red</span> and <span style='background-color: #FBF3DB; font-weight:600'>pale</span> word." as NSString
        let spans = HTMLColorSpans.spans(in: text)
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].textHex, "#e03e3e")
        XCTAssertNil(spans[0].backgroundHex)
        XCTAssertEqual(text.substring(with: spans[0].contentRange), "red")
        XCTAssertEqual(spans[1].backgroundHex, "#fbf3db")
        XCTAssertEqual(text.substring(with: spans[1].contentRange), "pale")
    }

    func testCSSColourFormsAreRead() {
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "#0b6"), "#00bb66")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "rgb(224, 62, 62)"), "#e03e3e")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "rgba(224, 62, 62, 0.5)"), "#e03e3e80")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "#E03E3E !important"), "#e03e3e")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "Yellow"), "#ffff00")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "hsl(0, 100%, 50%)"), "#ff0000")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "rgb(255 0 0 / 50%)"), "#ff000080")
        XCTAssertEqual(HTMLColorSpans.hex(ofCSSColor: "rgb(300, 0, 0)"), "#ff0000", "CSS keeps a channel within its limits.")
        XCTAssertNil(HTMLColorSpans.hex(ofCSSColor: "var(--color-red)"), "A theme's colour is not known here.")
        XCTAssertNil(HTMLColorSpans.hex(ofCSSColor: "inherit"))
    }

    /// A background with a name was not drawn, and beside a background as hex the text's named colour was lost.
    func testASpanWithNamedColoursIsDrawnListedAndEdited() {
        let note = "<span style=\"color: red; background: #ffff00\">both</span> <span style=\"background-color:yellow\">pale</span>"
        let spans = HTMLColorSpans.spans(in: note as NSString)
        XCTAssertEqual(spans.map(\.textHex), ["#ff0000", nil])
        XCTAssertEqual(spans.map(\.backgroundHex), ["#ffff00", "#ffff00"])
        XCTAssertEqual(HTMLColorSpans.textWithoutTags(note), "both pale")
        let cursor = NSRange(location: (note as NSString).range(of: "pale").location + 1, length: 0)
        XCTAssertEqual(applying(HTMLColorSpans.removingColor(in: note as NSString, selection: cursor), to: note),
                       "<span style=\"color: red; background: #ffff00\">both</span> pale")
    }

    func testNestedSpansCodeAndUnclosedSpans() {
        let nested = "<span style=\"color:#111111\">a <span style=\"color:#222222\">b</span> c</span>" as NSString
        let spans = HTMLColorSpans.spans(in: nested)
        XCTAssertEqual(spans.map(\.textHex), ["#111111", "#222222"])
        XCTAssertEqual(spans.map(\.depth), [0, 1], "The inner span is deeper and wins.")
        XCTAssertTrue(HTMLColorSpans.spans(in: "`<span style=\"color:#e03e3e\">x</span>`" as NSString).isEmpty, "A span in code is text.")
        XCTAssertTrue(HTMLColorSpans.spans(in: "<span style=\"color:#e03e3e\">never closed" as NSString).isEmpty)
        XCTAssertTrue(HTMLColorSpans.spans(in: "<span class=\"x\">no colour</span>" as NSString).isEmpty)
    }

    func testTheReadingViewGetsColourAndBackgroundMarkers() {
        let marked = ReadingInlineHTML.markingColorSpans(in: "<span style=\"color:#e03e3e;background-color:#fbf3db\">both</span>!")
        let expected = String(ReadingMarkers.colorStartMarker) + "#e03e3e" + String(ReadingMarkers.colorHexEndMarker)
            + String(ReadingMarkers.backgroundStartMarker) + "#fbf3db" + String(ReadingMarkers.colorHexEndMarker) + "both"
            + String(ReadingMarkers.backgroundEndMarker) + String(ReadingMarkers.colorEndMarker) + "!"
        XCTAssertEqual(marked, expected)
    }

    func testANotesOwnBackgroundMarkerCharacterIsEscaped() {
        let own = "icon \u{E00E} glyph"
        XCTAssertFalse(ReadingMarkers.escaping(own).contains(ReadingMarkers.backgroundEndMarker))
    }

    func testTheColourCommandRecoloursASpanKeepingItsOtherStyle() {
        let note = "See <span style=\"color:#e03e3e; font-weight:600\">this</span> now."
        let cursor = NSRange(location: (note as NSString).range(of: "this").location + 1, length: 0)
        let recolored = applying(HTMLColorSpans.recoloring(in: note as NSString, selection: cursor, hex: "#0B6E99"), to: note)
        XCTAssertEqual(recolored, "See <span style=\"font-weight:600;color:#0b6e99\">this</span> now.")
        XCTAssertNil(HTMLColorSpans.recoloring(in: note as NSString, selection: NSRange(location: 0, length: 0), hex: "#0b6e99"), "Outside a span.")
    }

    func testRemoveTakesTheColoursOutAndTheSpanWhenNothingElseIsLeft() {
        let note = "See <span style=\"color:#e03e3e\">this</span> now."
        let cursor = NSRange(location: (note as NSString).range(of: "this").location + 2, length: 0)
        let edit = HTMLColorSpans.removingColor(in: note as NSString, selection: cursor)
        XCTAssertEqual(applying(edit, to: note), "See this now.")
        XCTAssertEqual(edit?.selectionAfter, NSRange(location: 6, length: 0), "The cursor stays in the word.")
        let styled = "<span style=\"color:#e03e3e;font-style:italic\">x</span>"
        XCTAssertEqual(applying(HTMLColorSpans.removingColor(in: styled as NSString, selection: NSRange(location: 47, length: 0)), to: styled),
                       "<span style=\"font-style:italic\">x</span>")
    }

    func testAColouredHeadingIsListedWithoutItsTags() {
        XCTAssertEqual(HTMLColorSpans.textWithoutTags("<span style=\"color:#e05a52\">Admin</span> and <span style='background:#fbf3db'>dates</span>"),
                       "Admin and dates")
        XCTAssertEqual(HTMLColorSpans.textWithoutTags("Plain <b>bold</b>"), "Plain <b>bold</b>", "Other HTML is not a colour span.")
        XCTAssertEqual(HTMLColorSpans.textWithoutTags("`<span style=\"color:red\">code</span>`"), "`<span style=\"color:red\">code</span>`")
    }

    /// The community plugin Highlightr writes each highlight as a `<mark>` with a background: all were drawn in one colour.
    func testAMarkWithABackgroundTakesItInPlaceOfThePlainHighlight() {
        let note = "<mark style=\"background: #FF5582A6;\">pink <span style=\"color:red\">red</span></mark> and <mark>plain</mark>"
        let spans = HTMLColorSpans.spans(in: note as NSString)
        XCTAssertEqual(spans.map(\.backgroundHex), ["#ff5582a6", nil])
        XCTAssertEqual(spans.map(\.textHex), [nil, "#ff0000"])
        XCTAssertEqual(spans.map(\.depth), [0, 1])
        XCTAssertTrue(HTMLColorSpans.spans(in: "<mark style=\"color:red\">highlighted</mark>" as NSString).isEmpty, "Without a background it stays a highlight.")

        let prepared = ReadingInlineHTML.prepared("<mark style=\"background:#ff5582\">pink</mark> <mark>plain</mark>")
        XCTAssertEqual(prepared, String(ReadingMarkers.backgroundStartMarker) + "#ff5582" + String(ReadingMarkers.colorHexEndMarker) + "pink"
            + String(ReadingMarkers.backgroundEndMarker) + " " + String(ReadingMarkers.highlightStartMarker) + "plain" + String(ReadingMarkers.highlightEndMarker))

        for noBackground in ["none", "transparent"] {
            XCTAssertEqual(HTMLColorSpans.spans(in: "<mark style=\"background: \(noBackground)\">plain</mark>" as NSString).map(\.backgroundHex), ["#00000000"])
        }
        XCTAssertTrue(HTMLColorSpans.spans(in: "<mark style=\"background: url('a;b.png')\">picture</mark>" as NSString).isEmpty)

        // Tags that cross pair by their names.
        let crossing = "<mark>a <span style=\"color:#111111\">b</mark> c</span>" as NSString
        XCTAssertEqual(HTMLColorSpans.spans(in: crossing).map { span in crossing.substring(with: span.contentRange) }, ["b</mark> c"])
    }

    /// Paired over the blank line, the words after it were coloured in a note just opened and lost the colour at the next key.
    func testABlankLineEndsASpanThatWasNotClosed() {
        let note = "<span style=\"color:red\">first\nstill</span>\n\n<span style=\"color:red\">open\n \t\nnot</span> <mark style=\"background:#ff5582\">pink</mark>\n" as NSString
        XCTAssertEqual(HTMLColorSpans.spans(in: note).map { span in note.substring(with: span.contentRange) }, ["first\nstill", "pink"])
    }

    /// A tag may go over lines, but one read over a blank line was a tag in a note just opened and none at the next key.
    func testATagWrittenOverLinesEndsAtABlankLine() {
        let note = "<span\n style=\"color:red\n\">one</span> <span\n\nstyle=\"color:red\">two</span>\n\n<span style=\"color:red\n \t\n\">three</span>\n" as NSString
        XCTAssertEqual(HTMLColorSpans.spans(in: note).map { span in note.substring(with: span.contentRange) }, ["one"])
    }

    /// The reading view showed the Markdown it writes for them: `**` where a `<b>` stands, in both paragraphs.
    func testATagNotClosedInItsParagraphIsNotShown() {
        XCTAssertEqual(ReadingInlineHTML.prepared("a <b>bold\n\nb</b> c <i>d</i> <code>e"), "a bold\n\nb c *d* e")
        XCTAssertEqual(ReadingInlineHTML.prepared("<b>over\nlines</b> <b>x <i>y</b> z"), "**over\nlines** **x y** z")
        XCTAssertEqual(ReadingInlineHTML.prepared("<i class=\"icon\"></i> Home <b> </b>"), " Home  ", "An icon of a font, which has no words.")
    }

    /// So with a comment: one opened in a paragraph and closed far below took the tags between them their size and colour.
    func testACommentNotClosedInItsParagraphHidesNoTagsBelow() {
        let note = "a <!-- b\n\n<small>small</small>\n\nc --> <!-- <big>x</big>\n--> <big>big</big>\n" as NSString
        XCTAssertEqual(InlineHTMLStyleTags.found(in: note).elements.map { element in note.substring(with: element.contentRange) }, ["small", "big"])
    }
}
