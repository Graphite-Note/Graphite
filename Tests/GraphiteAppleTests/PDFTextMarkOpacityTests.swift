/**
 * File: PDFTextMarkOpacityTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The opacity of another application's highlight, underline or strikethrough: read from the file however it
 *              is written there, and kept by a mark made again after its removal and by one given another colour.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
@testable import GraphiteApple

final class PDFTextMarkOpacityTests: XCTestCase {
    /// A page with one mark on its text. `entries` are added to the mark's dictionary, whose appearance, if it names one,
    /// is object 5 and draws `appearance` with the graphics state `/Half`, which is half see-through.
    private func page(marked subtype: String = "Highlight", _ entries: String, appearance: String = "") throws -> PDFPage {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Annots [4 0 R] >>",
            "<< /Type /Annot /Subtype /\(subtype) /Rect [58 493 152 517] /QuadPoints [60 515 150 515 60 495 150 495] /C [1 0.8 0] /T (Anna) /Contents (Why?) \(entries) >>",
            "<< /Type /XObject /Subtype /Form /BBox [58 493 152 517] /Resources << /ExtGState << /Half << /CA 0.5 /ca 0.5 /BM /Multiply >> >> >> /Length \(appearance.utf8.count) >>\nstream\n\(appearance)\nendstream",
        ]
        var text = "%PDF-1.7\n", offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(text.utf8.count)
            text += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let tableOffset = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + offsets.map { offset in String(format: "%010d 00000 n \n", offset) }.joined()
        text += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(tableOffset)\n%%EOF\n"
        return try firstPage(of: Data(text.utf8))
    }

    private var documents: [PDFDocument] = []

    /// The document is kept: a page does not keep its own.
    private func firstPage(of data: Data) throws -> PDFPage {
        let document = try XCTUnwrap(PDFDocument(data: data))
        documents.append(document)
        return try XCTUnwrap(document.page(at: 0))
    }

    private func writtenAndOpened(_ page: PDFPage) throws -> PDFPage {
        try firstPage(of: XCTUnwrap(page.document?.dataRepresentation()))
    }

    private func mark(on page: PDFPage) throws -> PDFMarkup {
        let marks = page.annotations.compactMap(PDFMarkup.withOpacity(of:))
        XCTAssertEqual(marks.count, 1)
        return try XCTUnwrap(marks.first)
    }

    private func opacity(on page: PDFPage) throws -> Double { try XCTUnwrap(mark(on: page).originalDetails).alpha }

    func testTheOpacityIsReadHoweverItIsWritten() throws {
        XCTAssertEqual(try opacity(on: page("/CA 0.5 /NM (theirs)")), 0.5, accuracy: 0.001, "In the mark's dictionary alone.")
        XCTAssertEqual(try opacity(on: page("/CA 0.5")), 0.5, accuracy: 0.001, "A mark without a name.")
        XCTAssertEqual(try opacity(on: page("/NM (theirs) /AP << /N 5 0 R >>", appearance: "/Half gs 1 0.8 0 rg 60 495 90 20 re f")), 0.5, accuracy: 0.001,
                       "In the appearance alone, as Preview writes it.")
        XCTAssertEqual(try opacity(on: page(marked: "Underline", "/NM (theirs) /AP << /N 5 0 R >>", appearance: "/Half gs 60 496 m 150 496 l S")), 0.5,
                       accuracy: 0.001, "An underline drawn as a line.")
        XCTAssertEqual(try opacity(on: page("/CA 0.5 /NM (theirs) /AP << /N 5 0 R >>", appearance: "1 0.8 0 rg 60 495 90 20 re f")), 1, accuracy: 0.001,
                       "What is drawn comes first, as readers show that.")
        XCTAssertEqual(try opacity(on: page("/NM (theirs)")), 1, "A mark that says nothing is opaque.")
        XCTAssertEqual(try opacity(on: page("/CA 0 /NM (theirs)")), 1, "A mark PDFKit shows does not come back invisible.")
    }

    func testAMarkMadeAgainKeepsItsOpacityAndItsComment() throws {
        for entries in ["/CA 0.5 /NM (theirs)", "/CA 0.5"] {
            let page = try page(entries)
            let removed = try mark(on: page)
            page.removeAnnotation(try XCTUnwrap(page.annotations.first))
            let pageWithoutTheMark = try writtenAndOpened(page)
            XCTAssertTrue(pageWithoutTheMark.annotations.isEmpty)

            pageWithoutTheMark.addAnnotation(try removed.makeAnnotation(on: pageWithoutTheMark, authorName: "Somebody else"))
            let details = try XCTUnwrap(mark(on: writtenAndOpened(pageWithoutTheMark)).originalDetails)
            XCTAssertEqual(details.alpha, 0.5, accuracy: 0.001)
            XCTAssertEqual(details.note, "Why?")
            XCTAssertEqual(details.author, "Anna")
        }
    }

    func testAnotherColorKeepsTheOpacity() throws {
        let page = try page("/CA 0.5 /NM (theirs)")
        PDFMarkup.recolor(try XCTUnwrap(page.annotations.first), to: .blue)
        let recolored = try mark(on: writtenAndOpened(page))
        XCTAssertTrue(recolored.hasColor(.blue))
        XCTAssertEqual(try XCTUnwrap(recolored.originalDetails).alpha, 0.5, accuracy: 0.001)

        PDFMarkup.recolor(try XCTUnwrap(page.annotations.first), to: .green)
        XCTAssertEqual(try opacity(on: writtenAndOpened(page)), 0.5, accuracy: 0.001, "And a colour after that.")
    }
}
