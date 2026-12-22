/**
 * File: PDFLinkedTextTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Links made from a highlight or selected text, and what a link's rectangle or annotation stands for on the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import GraphiteCore
import GraphiteTestSupport
import PDFKit
import XCTest
@testable import GraphiteApple

final class PDFLinkedTextTests: XCTestCase {
    private struct Lecture {
        let document: PDFDocument
        let page: PDFPage
        let mark: PDFAnnotation
    }

    private func makeLecture() throws -> Lecture {
        let document = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(HighlightedLecturePDF.data())))
        let page = try XCTUnwrap(document.page(at: HighlightedLecturePDF.highlightedPageIndex))
        return Lecture(document: document, page: page, mark: try XCTUnwrap(page.annotations.first))
    }

    // MARK: Making links

    func testAHighlightsLinkHasItsTextAndRectangle() throws {
        let lecture = try makeLecture()
        let linkedText = try XCTUnwrap(PDFLinkedText(mark: lecture.mark, on: lecture.page, in: lecture.document))
        XCTAssertEqual(linkedText.pageIndex, HighlightedLecturePDF.highlightedPageIndex)
        XCTAssertEqual(linkedText.text.trimmingCharacters(in: .whitespacesAndNewlines), HighlightedLecturePDF.highlightedText)
        XCTAssertEqual(linkedText.region, lecture.mark.bounds)
        XCTAssertEqual(linkedText.place?.pageNumber, HighlightedLecturePDF.highlightedPageIndex + 1)
    }

    func testASelectionOverTwoPagesLinksToItsStart() throws {
        let lecture = try makeLecture()
        let nextPage = try XCTUnwrap(lecture.document.page(at: 2))
        let selection = try XCTUnwrap(lecture.document.selection(from: lecture.page, atCharacterIndex: 40, to: nextPage, atCharacterIndex: 10))
        let linkedText = try XCTUnwrap(PDFLinkedText(selection: selection, in: lecture.document))
        XCTAssertEqual(linkedText.pageIndex, 1)
        XCTAssertEqual(linkedText.region, selection.bounds(for: lecture.page))
        XCTAssertNil(PDFLinkedText(selection: PDFSelection(document: lecture.document), in: lecture.document), "Nothing selected, nothing to link to.")
    }

    // MARK: Following links

    func testAWrittenRectangleFindsItsHighlightAndShowsTextAroundIt() throws {
        let lecture = try makeLecture()
        let place = try XCTUnwrap(PDFLinkedText(mark: lecture.mark, on: lecture.page, in: lecture.document)?.place)
        let region = try XCTUnwrap(PDFLinkedRegion(place, annotationRectangle: nil, on: lecture.page))
        XCTAssertTrue(region.isAnnotated)
        XCTAssertEqual(region.lines.count, 1)
        let lineAbove = try XCTUnwrap(HighlightedLecturePDF.bounds(of: "gain grows", on: lecture.page))
        XCTAssertTrue(region.shownBounds(on: lecture.page).intersects(lineAbove), "The embed shows the text beside the highlight too.")

        lecture.page.removeAnnotation(lecture.mark)
        let regionAfterwards = try XCTUnwrap(PDFLinkedRegion(place, annotationRectangle: nil, on: lecture.page))
        XCTAssertFalse(regionAfterwards.isAnnotated)
        XCTAssertEqual(regionAfterwards.shownBounds(on: lecture.page), place.region, "A rectangle without a highlight is shown as written.")
    }

    func testAnAnnotationsRectangleCountsOnlyWhileThePageHasAnAnnotationThere() throws {
        let lecture = try makeLecture()
        let place = try XCTUnwrap(PDFLinkPlace(fragment: "page=2&annotation=9R"))
        XCTAssertEqual(PDFLinkedRegion(place, annotationRectangle: lecture.mark.bounds, on: lecture.page)?.isAnnotated, true)
        XCTAssertNil(PDFLinkedRegion(place, annotationRectangle: CGRect(x: 5, y: 5, width: 30, height: 30), on: lecture.page),
                     "The number belongs to another object now, so the link shows its page.")
    }

    func testARectangleOffThePageIsNotAPlace() throws {
        let lecture = try makeLecture()
        XCTAssertNil(PDFLinkedRegion(CGRect(x: 500, y: 700, width: 40, height: 40), on: lecture.page))
    }

    // MARK: Annotations by number

    func testAnAnnotationWrittenOutIsFoundByItsWholeNumber() {
        let file = Data("""
            %PDF-1.7
            142 0 obj
            << /Type /Annot /Subtype /Square /Rect [1 1 2 2] >>
            endobj
            42 0 obj
            << /Type /Annot /Subtype /Highlight /Rect [72 520.5 300 540] >>
            endobj
            43 0 obj
            << /Length 3 >>
            endobj
            """.utf8)
        func rectangle(_ number: Int, generation: Int = 0) -> CGRect? {
            PDFAnnotationObjectLookup.rectangle(of: PDFLinkPlace.AnnotationObject(number: number, generation: generation), in: file)
        }
        XCTAssertEqual(rectangle(42), CGRect(x: 72, y: 520.5, width: 228, height: 19.5))
        XCTAssertEqual(rectangle(142), CGRect(x: 1, y: 1, width: 1, height: 1))
        XCTAssertNil(rectangle(42, generation: 1))
        XCTAssertNil(rectangle(43), "Not an annotation.")
        XCTAssertNil(rectangle(2), "\"42 0 obj\" ends with \"2 0 obj\".")
    }

    /// PDF++ saves with pdf-lib, which writes annotations into compressed object streams.
    func testAnAnnotationInACompressedObjectStreamIsFound() throws {
        let objects = ["<< /Type /Annot /Subtype /Underline /Rect [10 20 30 40] >>", "<< /Type /Annot /Subtype /Highlight /Rect [50 60 90 75] >>"]
        let index = "7 0 8 \(objects[0].utf8.count + 1) "
        let contents = Data((index + objects.joined(separator: " ")).utf8)
        var compressed = Data([0x78, 0x9C])
        compressed.append(try (contents as NSData).compressed(using: .zlib) as Data)
        var file = Data("%PDF-1.7\n5 0 obj\n<< /Type /ObjStm /N 2 /First \(index.utf8.count) /Filter /FlateDecode /Length \(compressed.count) >>\nstream\n".utf8)
        file.append(compressed)
        file.append(Data("\nendstream\nendobj\n".utf8))

        XCTAssertEqual(PDFAnnotationObjectLookup.rectangle(of: PDFLinkPlace.AnnotationObject(number: 8), in: file), CGRect(x: 50, y: 60, width: 40, height: 15))
        XCTAssertEqual(PDFAnnotationObjectLookup.rectangle(of: PDFLinkPlace.AnnotationObject(number: 7), in: file), CGRect(x: 10, y: 20, width: 20, height: 20))
        XCTAssertNil(PDFAnnotationObjectLookup.rectangle(of: PDFLinkPlace.AnnotationObject(number: 9), in: file))
    }
}
