/**
 * File: PictureRowsTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Which lines are a row of pictures the phone draws as a grid, how several photos are written on one
 *              line, and how the reading view's runs of Markdown are cut around such lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore

final class PictureRowsTests: XCTestCase {
    func testTwoOrMorePicturesAloneOnALineAreARow() throws {
        let pictures = try XCTUnwrap(PictureRows.pictures(onLine: "![[a.jpg]] ![[Photos/b.png]] ![c](c.heic)"))
        XCTAssertEqual(pictures.map(\.target), ["a.jpg", "Photos/b.png", "c.heic"])
    }

    func testOnePictureTextASizeAPDFAListAQuoteOrIndentationIsNoRow() {
        XCTAssertNil(PictureRows.pictures(onLine: "![[a.jpg]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "See ![[a.jpg]] ![[b.jpg]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "![[a.jpg|200]] ![[b.jpg]]"), "A sized picture keeps Obsidian's drawing.")
        XCTAssertNil(PictureRows.pictures(onLine: "![[a.jpg]] ![[Slides.pdf]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "- ![[a.jpg]] ![[b.jpg]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "> ![[a.jpg]] ![[b.jpg]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "  ![[a.jpg]] ![[b.jpg]]"))
        XCTAssertNil(PictureRows.pictures(onLine: "`![[a.jpg]] ![[b.jpg]]`"))
    }

    func testSeveralPhotosAreWrittenOnOneLineASpaceApart() {
        XCTAssertEqual(PictureRows.rowText(of: ["![[a.jpg]]", "![[b.jpg]]\n"]), "![[a.jpg]] ![[b.jpg]]")
    }

    func testTheReadingViewCutsARunAroundItsRowAndKeepsWhereEachLineIs() {
        let body = "Before the trip\n![[a.jpg]] ![[b.jpg]]\nAfter it"
        let blocks = PictureRows.separatingPictureRows(NotePreviewDocument.locatedBlocks(from: body))
        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(blocks[0].block, .markdown("Before the trip"))
        guard case .pictureRow(let pictures) = blocks[1].block else { return XCTFail("A row: \(blocks[1].block)") }
        XCTAssertEqual(pictures.count, 2)
        XCTAssertEqual(blocks[1].startOffset, 16)
        XCTAssertEqual(blocks[2].block, .markdown("After it"))
        XCTAssertEqual(blocks[2].lineStartOffsets, [38])
    }

    func testARowContinuingAListOrInsideCodeStaysInItsRun() {
        let listBody = "- milk\n![[a.jpg]] ![[b.jpg]]"
        XCTAssertEqual(PictureRows.separatingPictureRows(NotePreviewDocument.locatedBlocks(from: listBody)).map(\.block),
                       NotePreviewDocument.locatedBlocks(from: listBody).map(\.block))
        let codeBody = "```\n![[a.jpg]] ![[b.jpg]]\n```"
        XCTAssertEqual(PictureRows.separatingPictureRows(NotePreviewDocument.locatedBlocks(from: codeBody)).map(\.block),
                       NotePreviewDocument.locatedBlocks(from: codeBody).map(\.block))
    }
}
