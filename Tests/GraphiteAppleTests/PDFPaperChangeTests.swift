/**
 * File: PDFPaperChangeTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Change Template on a page: the new paper fills the page, in its size or another kept from its top-left
 *              corner, a page smaller than its writing grows to hold it, and its annotations and Graphite's keys are kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
import PDFKit
import CoreText
@testable import GraphiteApple

final class PDFPaperChangeTests: XCTestCase {
    private func textPage(_ text: String, width: Double = 595, height: Double = 842) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 24, nil)]))
        context.textPosition = CGPoint(x: 40, y: height / 2)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    /// A page with a highlight-like square, an ink annotation carrying a Graphite key, and a link.
    private func annotatedPage(rotation: Int = 0) throws -> Data {
        let document = try XCTUnwrap(PDFDocument(data: try textPage("Old lecture")))
        let page = try XCTUnwrap(document.page(at: 0))
        let ink = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 200, height: 50), forType: .ink, withProperties: nil)
        #if canImport(UIKit)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 200, y: 50))
        #else
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.line(to: CGPoint(x: 200, y: 50))
        #endif
        ink.add(path)
        ink.setValue("drawing-record", forAnnotationKey: PDFPageManager.drawingKey)
        page.addAnnotation(ink)
        let link = PDFAnnotation(bounds: CGRect(x: 50, y: 700, width: 100, height: 20), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.com")
        page.addAnnotation(link)
        page.rotation = rotation
        return try XCTUnwrap(document.dataRepresentation())
    }

    private func change(_ pageData: Data, to size: CGSize? = nil, paper: @escaping (CGSize) throws -> Data) throws -> (PDFPage, Bool) {
        let result = try PDFPaperChange.pageData(changingPaperOf: pageData, to: size, paper: paper)
        let document = try XCTUnwrap(PDFDocument(data: result.pageData))
        XCTAssertEqual(document.pageCount, 1)
        return (try XCTUnwrap(document.page(at: 0)), result.grewToFitWriting)
    }

    func testThePaperIsReplacedAndTheAnnotationsKept() throws {
        var askedSize: CGSize?
        let (page, grew) = try change(try annotatedPage()) { size in
            askedSize = size
            return try self.textPage("Squared paper")
        }
        XCTAssertEqual(askedSize, CGSize(width: 595, height: 842), "The paper is made for the size the page is shown.")
        XCTAssertFalse(grew)
        let text = page.string ?? ""
        XCTAssertTrue(text.contains("Squared"), "The new paper is drawn as vectors, its text still text.")
        XCTAssertFalse(text.contains("Old lecture"), "What was printed on the page is gone.")
        XCTAssertEqual(page.bounds(for: .mediaBox).size, CGSize(width: 595, height: 842))
        let ink = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" })
        XCTAssertEqual(ink.bounds, CGRect(x: 100, y: 100, width: 200, height: 50))
        XCTAssertEqual(ink.value(forAnnotationKey: PDFPageManager.drawingKey) as? String, "drawing-record", "Graphite's record to edit the ink again is kept.")
        XCTAssertEqual(page.annotations.first { annotation in annotation.type == "Link" }?.url, URL(string: "https://example.com"))
    }

    func testABiggerPageKeepsItsTopLeftCornerAndGainsRoom() throws {
        let a3Landscape = CGSize(width: 1191, height: 842)
        let (page, grew) = try change(try annotatedPage(), to: a3Landscape) { size in try self.textPage("Dotted", width: size.width, height: size.height) }
        XCTAssertFalse(grew)
        XCTAssertEqual(page.bounds(for: .cropBox), CGRect(x: 0, y: 0, width: 1191, height: 842), "The top-left corner stays: A4's height is A3 landscape's.")
        XCTAssertTrue((page.string ?? "").contains("Dotted"))
        let ink = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" })
        XCTAssertEqual(ink.bounds, CGRect(x: 100, y: 100, width: 200, height: 50), "The ink is where it was from the top-left corner.")
        XCTAssertEqual(ink.value(forAnnotationKey: PDFPageManager.drawingKey) as? String, "drawing-record")
    }

    func testATallerPageGainsRoomBelowAndTheWritingStaysAtTheTop() throws {
        let (page, _) = try change(try annotatedPage(), to: CGSize(width: 842, height: 1191)) { size in try self.textPage("Lined", width: size.width, height: size.height) }
        // PDFKit writes the box from zero and moves what is on the page with it: distances from the top-left corner count.
        let box = page.bounds(for: .cropBox)
        XCTAssertEqual(box.size, CGSize(width: 842, height: 1191))
        let link = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Link" })
        XCTAssertEqual(box.maxY - link.bounds.maxY, 842 - 720, accuracy: 0.5, "The link is as far from the top as before.")
        XCTAssertEqual(link.bounds.minX - box.minX, 50, accuracy: 0.5)
        let ink = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" })
        XCTAssertEqual(box.maxY - ink.bounds.maxY, 842 - 150, accuracy: 0.5, "The new room is below: the ink is as far from the top as before.")
    }

    func testASmallerPageGrowsToHoldItsWritingAndSaysSo() throws {
        let small = CGSize(width: 200, height: 200)
        let (page, grew) = try change(try annotatedPage(), to: small) { size in try self.textPage("Blank", width: size.width, height: size.height) }
        XCTAssertTrue(grew)
        let box = page.bounds(for: .cropBox)
        XCTAssertEqual(box.size, CGSize(width: 300, height: 742), "As wide as the ink's right edge, as tall as from the top to the ink's foot.")
        let link = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Link" })
        XCTAssertEqual(box.maxY - link.bounds.maxY, 842 - 720, accuracy: 0.5, "The top edge stays where it was.")
        for annotation in page.annotations {
            XCTAssertTrue(box.contains(annotation.bounds), "Nothing on the page is cut: \(annotation.type ?? "") at \(annotation.bounds).")
        }
        XCTAssertEqual(page.annotations.count, 2)
    }

    func testASmallerPageWithNothingOnItTakesTheSizeAsked() throws {
        let (page, grew) = try change(try textPage("Old lecture"), to: CGSize(width: 420, height: 595)) { size in
            try self.textPage("Blank", width: size.width, height: size.height)
        }
        XCTAssertFalse(grew)
        XCTAssertEqual(page.bounds(for: .cropBox).size, CGSize(width: 420, height: 595))
    }

    func testInkPastAnEdgeDoesNotMakeThePageGrow() throws {
        let document = try XCTUnwrap(PDFDocument(data: try annotatedPage()))
        let page = try XCTUnwrap(document.page(at: 0))
        let pastBottom = PDFAnnotation(bounds: CGRect(x: 300, y: -40, width: 200, height: 80), forType: .square, withProperties: nil)
        page.addAnnotation(pastBottom)
        let a4 = CGSize(width: 595, height: 842)
        let (changed, grew) = try change(try XCTUnwrap(document.dataRepresentation()), to: a4) { size in
            try self.textPage("Dotted", width: size.width, height: size.height)
        }
        XCTAssertFalse(grew, "Only what showed on the page counts.")
        XCTAssertEqual(changed.bounds(for: .cropBox).size, a4)
        XCTAssertEqual(changed.annotations.count, 3, "The annotation past the edge is kept, as it was.")
    }

    func testATurnedPageKeepsItsTurnAndGetsUprightPaper() throws {
        let (page, _) = try change(try annotatedPage(rotation: 90), to: CGSize(width: 1191, height: 842)) { _ in
            try self.textPage("Wide", width: 842, height: 595)
        }
        XCTAssertEqual(page.rotation, 90)
        XCTAssertEqual(PDFPaperChange.shownSize(of: page), CGSize(width: 842, height: 595), "A page turned with Rotate keeps its size.")
        XCTAssertTrue((page.string ?? "").contains("Wide"))
        XCTAssertEqual(page.annotations.count, 2)
    }

    func testAPageThatIsNoPDFIsRefused() {
        XCTAssertThrowsError(try PDFPaperChange.pageData(changingPaperOf: Data("not a pdf".utf8)) { _ in Data() })
    }
}
