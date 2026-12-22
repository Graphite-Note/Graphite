/**
 * File: PDFLinkPlaceTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: The place a PDF link names after `#`, read from links Obsidian and PDF++ write, and written for a highlight.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import XCTest
@testable import GraphiteCore

final class PDFLinkPlaceTests: XCTestCase {
    func testAHighlightsLinkNamesItsPageItsTopForObsidianAndItsRectangle() throws {
        let place = try XCTUnwrap(PDFLinkPlace(pageNumber: 3, region: CGRect(x: 72.4, y: 520.2, width: 227.1, height: 19.3)))
        XCTAssertEqual(place.fragment, "page=3&offset=72,560,0&rect=72,520,300,540")
        XCTAssertEqual(PDFLinkPlace(fragment: place.fragment), place, "The link read back names the same place.")
    }

    func testARectangleWithoutAreaOrPageMakesNoLink() {
        XCTAssertNil(PDFLinkPlace(pageNumber: 1, region: .null))
        XCTAssertNil(PDFLinkPlace(pageNumber: 1, region: CGRect(x: 10, y: 10, width: 0, height: 20)))
        XCTAssertNil(PDFLinkPlace(pageNumber: 0, region: CGRect(x: 10, y: 10, width: 10, height: 20)))
    }

    func testPDFPlusPlusRectanglesAreRead() throws {
        let written = try XCTUnwrap(PDFLinkPlace(fragment: "page=2&rect=90.25,310,410,480.5&color=yellow"))
        XCTAssertEqual(written.pageNumber, 2)
        XCTAssertEqual(written.region, CGRect(x: 90.25, y: 310, width: 319.75, height: 170.5))
        XCTAssertTrue(written.isArea)
        XCTAssertEqual(PDFLinkPlace(fragment: "page=2&rect=410,480.5,90.25,310")?.region, written.region, "The corners come in either order.")
        XCTAssertEqual(PDFLinkPlace(fragment: "page=2&rect=90.25%2C310%2C410%2C480.5")?.region, written.region, "A Markdown link may escape the commas.")
    }

    func testAnnotationsAreReadByNumberAndGeneration() {
        XCTAssertEqual(PDFLinkPlace(fragment: "page=1&annotation=42R")?.annotation, PDFLinkPlace.AnnotationObject(number: 42))
        XCTAssertEqual(PDFLinkPlace(fragment: "page=1&annotation=42R1")?.annotation, PDFLinkPlace.AnnotationObject(number: 42, generation: 1))
        XCTAssertEqual(PDFLinkPlace(fragment: "page=1&annotation=42R1")?.fragment, "page=1&annotation=42R1")
        XCTAssertNil(PDFLinkPlace(fragment: "page=1&annotation=pdfjs_internal_7"))
    }

    func testAnOffsetIsAPointWithoutAnExtent() throws {
        let place = try XCTUnwrap(PDFLinkPlace(fragment: "page=4&offset=,650,0"))
        XCTAssertEqual(place.topLeft, CGPoint(x: 0, y: 650))
        XCTAssertFalse(place.isArea, "An embed of it shows the PDF's page, as in Obsidian.")
    }

    func testLinksThatNameOnlyAPageOrAreDamagedHaveNoPlace() {
        for fragment in ["page=3", "page=3&selection=4,0,6,12", "rect=1,2,3,4", "page=0&rect=1,2,3,4", "page=3&rect=1,2,3", "page=3&rect=1,2,3,wide",
                         "page=3&rect=1,2,1,4", "page=3&rect=nan,2,3,4", "page=3&rect=1e300,2,3,4", "page=3&offset=5", "page=3&annotation=R", "", "&=&"] {
            XCTAssertNil(PDFLinkPlace(fragment: fragment), fragment)
        }
    }
}
