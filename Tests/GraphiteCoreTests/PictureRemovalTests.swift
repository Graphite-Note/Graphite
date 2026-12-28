/**
 * File: PictureRemovalTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Taking a picture out of a note's Markdown: one of a row, a line of its own, in a list or a callout, and
 *              which embed a drawn picture is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
@testable import GraphiteCore

/// Docs/Inline-images-todo.md section 3.
final class PictureRemovalTests: XCTestCase {
    /// The text without the picture named `fileName` whose embed starts where `embed` is first written.
    private func removing(_ fileName: String, at embed: String, from text: String) -> String? {
        PictureRemoval.removing(pictureNamed: fileName, at: (text as NSString).range(of: embed).location, from: text as NSString) as String?
    }

    func testAPictureOfARowGoesWithTheSpaceBesideIt() {
        let text = "Text.\n\n![[a.png]] ![[b.png|200]] ![[c.png]]\n\nMore.\n"
        XCTAssertEqual(removing("a.png", at: "![[a", from: text), "Text.\n\n![[b.png|200]] ![[c.png]]\n\nMore.\n")
        XCTAssertEqual(removing("b.png", at: "![[b", from: text), "Text.\n\n![[a.png]] ![[c.png]]\n\nMore.\n")
        XCTAssertEqual(removing("c.png", at: "![[c", from: text), "Text.\n\n![[a.png]] ![[b.png|200]]\n\nMore.\n")
    }

    func testAPictureAloneOnItsLineTakesTheLineAndOneOfItsBlankLines() {
        XCTAssertEqual(removing("a.png", at: "![[a", from: "Text.\n\n![[a.png]]\n\nMore.\n"), "Text.\n\nMore.\n")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "Text.\r\n\r\n![[a.png]]\r\n\r\nMore.\r\n"), "Text.\r\n\r\nMore.\r\n")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "![[a.png]]\n\nMore.\n"), "More.\n", "No blank line is left at the note's start.")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "Text.\n\n![[a.png]]"), "Text.\n")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "![[a.png]]"), "")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "Text.\n\n![[a.png]] ^photo\n\nMore.\n"), "Text.\n\nMore.\n", "The line's name goes with it.")
    }

    func testAPictureOfAStackLeavesTheOthersTogether() {
        let text = "Text.\n\n![[a.png]]\n![[b.png]]\n![[c.png]]\n\nMore.\n"
        XCTAssertEqual(removing("b.png", at: "![[b", from: text), "Text.\n\n![[a.png]]\n![[c.png]]\n\nMore.\n")
        XCTAssertEqual(removing("c.png", at: "![[c", from: text), "Text.\n\n![[a.png]]\n![[b.png]]\n\nMore.\n")
    }

    func testWordsBesideAPictureStay() {
        XCTAssertEqual(removing("a.png", at: "![[a", from: "See ![[a.png]] here.\n"), "See here.\n")
    }

    func testAListItemGoesWithItsPictureUnlessLinesAreUnderIt() {
        XCTAssertEqual(removing("a.png", at: "![[a", from: "- one\n- ![[a.png]]\n- two\n"), "- one\n- two\n")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "- one\n- ![[a.png]]\n  - under\n"), "- one\n- \n  - under\n")
    }

    func testAPictureOfACalloutLeavesTheCalloutWhole() {
        XCTAssertEqual(removing("a.png", at: "![[a", from: "> [!note] Title\n> ![[a.png]]\n> Text.\n"), "> [!note] Title\n> Text.\n")
        XCTAssertEqual(removing("a.png", at: "![[a", from: "> [!note] Title\n> ![[a.png]] ![[b.png]]\n"), "> [!note] Title\n> ![[b.png]]\n")
    }

    func testAPictureBetweenTwoQuotesLeavesThemTwo() {
        XCTAssertEqual(removing("a.png", at: "![[a", from: "> One.\n![[a.png]]\n> Two.\n"), "> One.\n\n> Two.\n")
    }

    func testAMarkdownEmbedIsFoundByItsFilesName() {
        XCTAssertEqual(removing("My photo.png", at: "![", from: "Text.\n\n![A photo](Images/My%20photo.png)\n\nMore.\n"), "Text.\n\nMore.\n")
    }

    func testOnlyTheOneMeantOfTwoEmbedsOfAPictureGoes() {
        XCTAssertEqual(removing("a.png", at: "![[a.png|200]]", from: "![[a.png|100]] ![[a.png|200]]\n"), "![[a.png|100]]\n")
    }

    func testNothingGoesWhenThePictureIsNotThere() {
        XCTAssertNil(removing("b.png", at: "![[a", from: "Text.\n\n![[a.png]]\n"), "Another picture is there now.")
        XCTAssertNil(PictureRemoval.removing(pictureNamed: "a.png", at: 1, from: "Text.\n\n![[a.png]]\n"))
        XCTAssertNil(PictureRemoval.removing(pictureNamed: "a.png", at: 400, from: "![[a.png]]\n"))
    }

    func testADrawnPictureIsFoundAmongTheEmbedsOfItsBlock() {
        let text = "![[a.png]]\n\n![[a.png|100]] ![[Folder/b.png]] ![[a.png|200]]\n\nText.\n" as NSString
        let block = text.lineRange(for: text.range(of: "![[a.png|100]]"))
        let names = ["a.png", "b.png", "a.png"]
        XCTAssertEqual(PictureRemoval.location(ofDrawnPicture: 1, among: names, inBlock: block, of: text), text.range(of: "![[Folder").location)
        XCTAssertEqual(PictureRemoval.location(ofDrawnPicture: 2, among: names, inBlock: block, of: text), text.range(of: "![[a.png|200]]").location)
        XCTAssertNil(PictureRemoval.location(ofDrawnPicture: 0, among: ["a.png"], inBlock: block, of: text), "It could be either of the two.")
        XCTAssertNil(PictureRemoval.location(ofDrawnPicture: 0, among: ["c.png"], inBlock: block, of: text), "A picture of an embedded note.")
        XCTAssertNil(PictureRemoval.location(ofDrawnPicture: 0, among: ["a.png"], inBlock: NSRange(location: 0, length: 900), of: text))
    }
}
