/**
 * File: NoteSlideBlocksTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Blocks put under a note's slides: their places, one edit for all, the note's slides after it, and a note
 *              changed since its slides were read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import GraphiteCore

final class NoteSlideBlocksTests: XCTestCase {
    private static let talk = """
    ---
    place: Hall 2
    ---
    # Bread

    Flour, water, salt.

    ---

    ## Kneading
    - ten minutes
    - rest

    ***
    ## Baking

    """

    private func applying(_ edit: MarkdownTextEdit?, to text: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func blocks(_ names: [Int: String], in text: String) -> [NoteSlideBlock] {
        NoteSlides.slides(in: text).enumerated().compactMap { slideIndex, slide in
            names[slideIndex].map { name in NoteSlideBlock(slideRange: slide.noteRange, block: "![[\(name).png]]") }
        }
    }

    func testEachBlockGoesUnderTheLastLineOfItsSlideAndTheSlidesStayTheSame() throws {
        let text = Self.talk
        let edit = NoteSlides.edit(placing: blocks([0: "one", 1: "two", 2: "three"], in: text), ofSlidesIn: text, into: text,
                                   selection: NSRange(location: 0, length: 0))
        let edited = try applying(edit, to: text)
        XCTAssertTrue(edited.contains("Flour, water, salt.\n\n![[one.png]]\n\n---\n"), edited)
        XCTAssertTrue(edited.contains("- rest\n\n![[two.png]]\n\n***\n"), edited)
        XCTAssertTrue(edited.contains("## Baking\n\n![[three.png]]"), edited)
        let slides = NoteSlides.slides(in: edited)
        XCTAssertEqual(slides.count, 3, "Every separator still separates: \(edited)")
        for (slide, name) in zip(slides, ["one", "two", "three"]) { XCTAssertTrue(slide.markdown.contains("![[\(name).png]]")) }
        XCTAssertEqual(NoteSlides.slides(in: text).map(\.noteRange.length).count, slides.count)
    }

    /// `***` right under the slide's last line: without an empty line the embed would run into it.
    func testASeparatorRightUnderTheTextStaysASeparator() throws {
        let text = "One\n***\nTwo"
        let edited = try applying(NoteSlides.edit(placing: blocks([0: "ink"], in: text), ofSlidesIn: text, into: text, selection: NSRange(location: 0, length: 0)), to: text)
        XCTAssertEqual(edited, "One\n\n![[ink.png]]\n\n***\nTwo")
        XCTAssertEqual(NoteSlides.slides(in: edited).count, 2)
    }

    func testWindowsLineEndingsAreKept() throws {
        let text = "One\r\n\r\n---\r\n\r\nTwo\r\n"
        let edited = try applying(NoteSlides.edit(placing: blocks([0: "ink"], in: text), ofSlidesIn: text, into: text, selection: NSRange(location: 0, length: 0)), to: text)
        XCTAssertEqual(edited.replacingOccurrences(of: "\r\n", with: "").contains("\n"), false, "No line ends in \\n alone.")
        XCTAssertEqual(NoteSlides.slides(in: edited).count, 2)
    }

    func testTheSelectionStaysOnItsText() throws {
        let text = Self.talk
        let selection = (text as NSString).range(of: "Baking")
        let edit = try XCTUnwrap(NoteSlides.edit(placing: blocks([0: "one", 1: "two"], in: text), ofSlidesIn: text, into: text, selection: selection))
        let edited = try applying(edit, to: text) as NSString
        XCTAssertEqual(edited.substring(with: edit.selectionAfter), "Baking")
    }

    func testANoteChangedDuringTheTalkTakesTheBlocksAtTheSamePlacesOrAtItsEnd() throws {
        let text = Self.talk
        let slideBlocks = blocks([1: "two"], in: text)
        let changedAbove = text.replacingOccurrences(of: "# Bread", with: "# Bread and butter")
        let edited = try applying(NoteSlides.edit(placing: slideBlocks, ofSlidesIn: text, into: changedAbove, selection: NSRange(location: 0, length: 0)), to: changedAbove)
        XCTAssertTrue(edited.contains("- rest\n\n![[two.png]]\n\n***\n"), edited)

        let changedOnBothSides = changedAbove.replacingOccurrences(of: "## Baking", with: "## Oven")
        let atTheEnd = try applying(NoteSlides.edit(placing: slideBlocks, ofSlidesIn: text, into: changedOnBothSides, selection: NSRange(location: 0, length: 0)),
                                    to: changedOnBothSides)
        XCTAssertTrue(atTheEnd.contains("## Oven\n\n![[two.png]]"), "Its place is not found again: it goes to the note's end. \(atTheEnd)")
    }

    func testWithoutBlocksThereIsNoEdit() {
        XCTAssertNil(NoteSlides.edit(placing: [], ofSlidesIn: "One", into: "One", selection: NSRange(location: 0, length: 0)))
    }
}
