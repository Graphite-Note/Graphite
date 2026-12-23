/**
 * File: PictureLinkTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: A vault's picture written as the text of a Markdown link, `[![[Plate.png]]](https://example.com)`: it is an
 *              embed of its note, and Live Preview draws the picture alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class PictureLinkTests: XCTestCase {
    private func embeds(in note: String) throws -> [String] {
        let source = note as NSString
        return try MarkdownSemantics.parse(note).links.filter { link in link.isEmbed && link.isWiki }.map { link in source.substring(with: link.range) }
    }

    func testAPictureInALinksTextIsAnEmbedOfTheNote() throws {
        XCTAssertEqual(try embeds(in: "See [![[Plate.png|200]]](https://example.com) there."), ["![[Plate.png|200]]"])
        XCTAssertEqual(try embeds(in: "[Front ![[Front.png]] and ![[Back.png]] back](Plates.md)"), ["![[Front.png]]", "![[Back.png]]"])
        XCTAssertEqual(try embeds(in: "[![[Plate.png]]][site]\n\n[site]: https://example.com"), ["![[Plate.png]]"])
        XCTAssertEqual(try MarkdownSemantics.parse("[![[Plate.png]]](Plates.md)").links.map(\.target), ["Plates.md", "Plate.png"], "The link stays one.")
    }

    func testBracketsInALinkThatAreNoPictureStayItsText() throws {
        XCTAssertEqual(try MarkdownSemantics.parse("[[1]](https://example.com/one)").links.map(\.target), ["https://example.com/one"])
        XCTAssertEqual(try embeds(in: "[the `![[Plate.png]]` syntax](Syntax.md)"), [], "Code")
        XCTAssertEqual(try embeds(in: #"[\![[Plate.png]]](Syntax.md)"#), [], "Escaped")
        XCTAssertEqual(try embeds(in: "[words](<![[Plate.png]].md>)"), [], "The address")
        XCTAssertEqual(try MarkdownSemantics.parse("[![[Plate.png]] #plate](https://example.com)").tags, [], "A link's text holds no tag.")
    }

    func testSharingANoteAndThePictureViewerTakeALinkedPicture() {
        let note = "[![[Plate.png]]](https://example.com)\n"
        XCTAssertEqual(NoteShareContents.shownFiles(inNoteText: note).map(\.target), ["Plate.png"])
        XCTAssertEqual(NotePictureEmbeds.pictures(inNoteText: note).map(\.target), ["Plate.png"])
    }

    func testLivePreviewDrawsALinkedPictureWithoutTheLinksBrackets() throws {
        func pieces(_ line: String) throws -> [String] {
            try XCTUnwrap(LivePreviewBlockScanner.imageLinePieces(ofParagraphLine: line)).map { piece in
                switch piece {
                case .text(let text): text
                case .image(let embed): "picture \(embed.target) at \(embed.range.location)"
                case .listMarker(let marker): marker.marker
                }
            }
        }
        XCTAssertEqual(try pieces("[![[Plate.png]]](https://example.com)"), ["picture Plate.png at 1"])
        XCTAssertEqual(try pieces("See [![Plate|200](Plate.png)](Plates.md) there"), ["See", "picture Plate.png at 5", "there"])
        XCTAssertEqual(try pieces("[Look ![[Plate.png]] here](Plates.md \"All\") now"),
                       ["[Look](Plates.md \"All\")", "picture Plate.png at 6", "[here](Plates.md \"All\")", "now"], "Words beside the picture stay links.")
        XCTAssertEqual(try pieces("[![[Front.png]] and ![[Back.png]]](Plates.md)"),
                       ["picture Front.png at 1", "[and](Plates.md)", "picture Back.png at 20"])
        XCTAssertEqual(try pieces("[![[Plate.png]](Plates.md)"), ["[", "picture Plate.png at 1", "(Plates.md)"], "A link left open is no link.")
    }

    func testAWikilinkOrAPictureRightBeforeParenthesesStaysOne() throws {
        func links(_ note: String) throws -> [String] { try MarkdownSemantics.parse(note).links.map { link in (link.isWiki ? "wiki " : "") + link.target } }
        XCTAssertEqual(try links("[[Smith 2020]](p.12) and ![[Plate.png]](left)"), ["wiki Smith 2020", "wiki Plate.png"])
        XCTAssertEqual(try embeds(in: "[![[Plate.png]](https://example.com)"), ["![[Plate.png]]"], "A link left open")
        XCTAssertEqual(try links("| A | B |\n| --- | --- |\n| x\\|y | ![[Plate.png]](left) |"), ["wiki Plate.png"])
        let picturesAboveDivider = "[s]: Note.md\n![[Front.png|200]]![alt|120](Back.png)![[Front.png]] x\n---\n"
        XCTAssertEqual(try links(picturesAboveDivider), ["wiki Front.png", "Back.png", "wiki Front.png"])
    }

    func testTheSourceOfALinkedPictureLeadsWhereTheLinkDoes() {
        func target(in line: String, at index: Int) -> LinkInText? { LinkLocator.link(in: line, at: index, includesEnd: false) }
        XCTAssertEqual(target(in: "[![](Plate.png)](Plates.md)", at: 20), .note(target: "Plates.md", isWiki: false))
        XCTAssertEqual(target(in: "[![](Plate.png)](Plates.md)", at: 6), .note(target: "Plates.md", isWiki: false), "It was the picture.")
        XCTAssertEqual(target(in: "[![[Plate.png]]](Plates.md)", at: 20), .note(target: "Plates.md", isWiki: false))
        XCTAssertEqual(target(in: "[Smith [2020]](Smith.md)", at: 3), .note(target: "Smith.md", isWiki: false), "Brackets in the text")
        XCTAssertEqual(target(in: "[[Smith]](p.12)", at: 11), nil)
        XCTAssertEqual(target(in: "[a [b](B.md) c](C.md)", at: 4), .note(target: "B.md", isWiki: false), "The link inside is the link.")
    }

    func testAQuotesLinkedPictureHidesTheLinksBrackets() {
        let line = "> [![[Plate.png]]](Plates.md)" as NSString
        let hidden = MarkdownStyleScanner.spans(in: line, range: NSRange(location: 0, length: line.length))
            .filter { span in span.style == .concealableMarker }.map { span in line.substring(with: span.range) }
        XCTAssertTrue(hidden.contains("](Plates.md)"), "\(hidden)")
    }

    func testAPDFThatIsALinkIsItsViewerAlone() {
        XCTAssertEqual(ReadingPDFLine.segments(of: "[![[Lab.pdf]]](Lab.md) then")?.count, 2)
        let lastSegment = ReadingPDFLine.segments(of: "[![[Lab.pdf]]](Lab.md) then")?.last
        guard case .markdown("then", offsetInLine: 23)? = lastSegment else { return XCTFail("The link's brackets are left.") }
    }

    func testAPictureThatIsALinkMovesWithItsLink() throws {
        let text = "[![[Front.png]]](Front.md) ![[Back.png]]\n" as NSString
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: 0, in: text)
        XCTAssertEqual(pictures.map { picture in text.substring(with: picture.range) }, ["[![[Front.png]]](Front.md)", "![[Back.png]]"])
        let line = HandleBlock(kind: .paragraph, range: NSRange(location: 0, length: 40))
        let moved = try XCTUnwrap(EmbedMoveEditing.movedPicture(pictures[0], in: line, text: text))
        let edit = try XCTUnwrap(EmbedMoveEditing.placing(moved, beside: pictures[1].range, on: .right, in: text))
        XCTAssertEqual(text.replacingCharacters(in: edit.range, with: edit.replacement), "![[Back.png]] [![[Front.png]]](Front.md)\n")
    }

    func testLinkedPicturesAreNotTakenOutOfTheirTextAsAGrid() {
        XCTAssertNil(PictureRows.pictures(onLine: "[![[Front.png]]](Front.md) [![[Back.png]]](Back.md)"), "The grid's tiles lead nowhere.")
        XCTAssertNil(PictureRows.pictures(onLine: "[ ![[Front.png]] ](Front.md) ![[Back.png]]"))
        XCTAssertEqual(PictureRows.pictures(onLine: "![[Front.png]] ![[Back.png]]")?.count, 2)
    }
}
