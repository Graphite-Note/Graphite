/**
 * File: PDFPageAtEndTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: Pulling the pages up past the last one: how far a pull goes before it adds a page, the paper of the page
 *              it adds, its one undo step, and the zoom saved for writing.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 26/12/2026
 */

import XCTest
import PDFKit
import CoreText
import ImageIO
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFPageAtEndTests: XCTestCase {
    // MARK: How far the pull goes

    func testAPullIsMeasuredFromWhereTheEndOfThePagesRests() {
        // 3,000 points of pages in a view of 1,000 with 50 points of bars above and 80 of palette below rest at 2,080.
        func pull(to contentOffset: CGFloat) -> PDFPullPastEnd {
            PDFPullPastEnd(contentOffset: contentOffset, contentHeight: 3_000, viewHeight: 1_000, topInset: 50, bottomInset: 80)
        }
        XCTAssertEqual(pull(to: 1_500).distance, 0, "Pages in the middle are not pulled.")
        XCTAssertEqual(pull(to: 2_080).distance, 0)
        XCTAssertEqual(pull(to: 2_110).distance, 30)
        XCTAssertFalse(pull(to: 2_080 + PDFPullPastEnd.showingDistance - 1).isShown, "The give at the end of a scroll shows nothing.")
        XCTAssertTrue(pull(to: 2_080 + PDFPullPastEnd.showingDistance).isShown)
        XCTAssertFalse(pull(to: 2_080 + PDFPullPastEnd.addingDistanceAfterScroll - 1).addsPage)
        XCTAssertTrue(pull(to: 2_080 + PDFPullPastEnd.addingDistanceAfterScroll).addsPage)
        XCTAssertEqual(pull(to: 2_080 + PDFPullPastEnd.addingDistanceAfterScroll).progress, 1)
        XCTAssertEqual(pull(to: 2_080).progress, 0)
    }

    /// A pull that begins with the pages at their end needs less than the end of a scroll (issue #403).
    func testAPullFromTheEndOfThePagesIsShorter() {
        func pull(to contentOffset: CGFloat, addingDistance: CGFloat = PDFPullPastEnd.addingDistanceAfterScroll) -> PDFPullPastEnd {
            PDFPullPastEnd(contentOffset: contentOffset, contentHeight: 3_000, viewHeight: 1_000, topInset: 0, bottomInset: 0, addingDistance: addingDistance)
        }
        XCTAssertTrue(pull(to: 2_000).isAtEnd)
        XCTAssertTrue(pull(to: 1_992).isAtEnd, "A finger moves a little before it is known to scroll.")
        XCTAssertFalse(pull(to: 1_950).isAtEnd)
        XCTAssertFalse(pull(to: 2_060).addsPage)
        XCTAssertTrue(pull(to: 2_060, addingDistance: PDFPullPastEnd.addingDistanceFromEnd).addsPage)
        XCTAssertEqual(pull(to: 2_060, addingDistance: PDFPullPastEnd.addingDistanceFromEnd).progress, 1)
    }

    /// Two fingers that pull nearly always pinch a little too (issue #403).
    func testAPullOfTwoFingersMayChangeTheZoomALittle() {
        XCTAssertTrue(PDFPullPastEnd.isPull(scale: 1.1, scaleAtBeginning: 1))
        XCTAssertTrue(PDFPullPastEnd.isPull(scale: 0.9, scaleAtBeginning: 1))
        XCTAssertFalse(PDFPullPastEnd.isPull(scale: 1.3, scaleAtBeginning: 1), "A pinch.")
        XCTAssertFalse(PDFPullPastEnd.isPull(scale: 0.7, scaleAtBeginning: 1))
        XCTAssertFalse(PDFPullPastEnd.isPull(scale: 1, scaleAtBeginning: 0))
        // The end came 100 points past the edge, most of them from the zoom.
        let pull = PDFPullPastEnd(contentOffset: 2_100, contentHeight: 3_000, viewHeight: 1_000, topInset: 0, bottomInset: 0)
        XCTAssertTrue(pull.addsPage)
        XCTAssertFalse(pull.limited(to: 20).addsPage, "The fingers moved up only 20 points.")
        XCTAssertEqual(pull.limited(to: 20).distance, 20)
        XCTAssertEqual(pull.limited(to: -40).distance, 0)
        XCTAssertEqual(pull.limited(to: 400), pull)
    }

    func testPagesShorterThanTheViewArePulledFromItsTop() {
        let resting = PDFPullPastEnd(contentOffset: -50, contentHeight: 400, viewHeight: 1_000, topInset: 50, bottomInset: 0)
        XCTAssertEqual(resting.distance, 0)
        let pulled = PDFPullPastEnd(contentOffset: 60, contentHeight: 400, viewHeight: 1_000, topInset: 50, bottomInset: 0)
        XCTAssertEqual(pulled.distance, 110)
    }

    // MARK: The page it adds

    private func openNotebook(_ data: Data) async throws -> PDFSession {
        let location = try TemporaryVault.make(prefix: "PageAtEnd", for: self).root.appendingPathComponent("Notebook.pdf")
        try data.write(to: location)
        return try await PDFSession.open(location)
    }

    private var otherPaper: PaperSpecification { PaperSpecification(template: .grid) }

    /// A page as a picture, to compare the paper of two pages.
    private func picture(of page: PDFPage) throws -> Data {
        let image = page.thumbnail(of: CGSize(width: 300, height: 300), for: .cropBox)
        #if canImport(UIKit)
        return try XCTUnwrap(image.pngData())
        #else
        return try XCTUnwrap(image.tiffRepresentation)
        #endif
    }

    /// The largest difference of a color value, from 0 to 255, between the pictures of two pages of one size.
    private func largestDifference(between page: PDFPage, and otherPage: PDFPage) throws -> Int {
        func colorValues(of page: PDFPage) throws -> [UInt8] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(try picture(of: page) as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            var values = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try XCTUnwrap(CGContext(data: &values, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return values
        }
        let values = try colorValues(of: page), otherValues = try colorValues(of: otherPage)
        XCTAssertEqual(values.count, otherValues.count)
        return zip(values, otherValues).map { value, otherValue in abs(Int(value) - Int(otherValue)) }.max() ?? 0
    }

    /// The new page has the last page's lines, size and turn and nothing that was written on it, and is one undo step.
    func testTheNewPageHasTheLastPagesPaperWithoutItsInk() async throws {
        let session = try await openNotebook(try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled, spacing: 40), pageCount: 2))
        let emptyPicture = try picture(of: try XCTUnwrap(session.document.page(at: 1)))
        let stroke = PortableInkStroke(name: "ink-1", segments: [[CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 700)]], width: 20,
                                       red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
        try session.apply(.updateInk(PDFInkUpdate(pageIndex: 1, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke],
                                                  editableRecord: nil)))
        try await session.addPageAtEnd(otherPaper: otherPaper)
        XCTAssertEqual(session.pageCount, 3)
        XCTAssertEqual(session.currentPageIndex, 2, "The new page shows.")
        let lastPage = try XCTUnwrap(session.document.page(at: 1)), newPage = try XCTUnwrap(session.document.page(at: 2))
        XCTAssertFalse(lastPage.annotations.isEmpty, "The page written on keeps its ink.")
        XCTAssertTrue(newPage.annotations.isEmpty)
        XCTAssertTrue(PDFPlainPaper.isPaperOnly(lastPage), "Ink on it leaves a page paper.")
        XCTAssertEqual(newPage.bounds(for: .cropBox).size, lastPage.bounds(for: .cropBox).size)
        XCTAssertEqual(try picture(of: newPage), emptyPicture, "The new page is the last page's paper.")

        XCTAssertEqual(session.undoManager.undoActionName, "Add Page")
        session.undoManager.undo()
        XCTAssertEqual(session.pageCount, 2)
        session.undoManager.redo()
        XCTAssertEqual(session.pageCount, 3)
    }

    /// Pages added one after another keep the same paper and do not grow.
    func testPagesAddedOneAfterAnotherAreAlike() async throws {
        let session = try await openNotebook(try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .dotted), pageCount: 1))
        for _ in 0..<5 { try await session.addPageAtEnd(otherPaper: otherPaper) }
        XCTAssertEqual(session.pageCount, 6)
        let firstPage = try XCTUnwrap(session.document.page(at: 0)), firstCopy = try XCTUnwrap(session.document.page(at: 1))
        let lastCopy = try XCTUnwrap(session.document.page(at: 5))
        XCTAssertEqual(try picture(of: lastCopy), try picture(of: firstCopy), "Nothing adds up from copy to copy.")
        // PDFKit writes the dots' pattern anew, which draws up to 7 of 255 levels lighter or darker at a dot's edge.
        XCTAssertLessThanOrEqual(try largestDifference(between: firstPage, and: lastCopy), 10, "The dots stay where they are.")
        let first = try XCTUnwrap(PDFPlainPaper.pageData(withPaperOf: try XCTUnwrap(session.document.page(at: 0))))
        let last = try XCTUnwrap(PDFPlainPaper.pageData(withPaperOf: try XCTUnwrap(session.document.page(at: 5))))
        XCTAssertEqual(Double(last.count), Double(first.count), accuracy: Double(first.count) * 0.1)
    }

    /// A slide or a scan is not repeated: after a page with text or a picture comes the other paper, in the page's size.
    func testAfterAPageWithTextOrAPictureComesTheOtherPaper() async throws {
        for holdsPicture in [false, true] {
            let session = try await openNotebook(try slide(holdsPicture: holdsPicture))
            let slidePage = try XCTUnwrap(session.document.page(at: 0))
            XCTAssertNil(try PDFPlainPaper.pageData(withPaperOf: slidePage))
            XCTAssertFalse(PDFPlainPaper.isPaperOnly(slidePage))
            try await session.addPageAtEnd(otherPaper: otherPaper)
            let newPage = try XCTUnwrap(session.document.page(at: 1))
            XCTAssertEqual(newPage.bounds(for: .cropBox).size, CGSize(width: 960, height: 540))
            XCTAssertNotNil(try PDFPlainPaper.pageData(withPaperOf: newPage), "The new page is paper only.")
        }
    }

    /// A page exported by another app holds its handwriting as lines of the page itself: the paper under it cannot be told
    /// from it, so the writing is not repeated either.
    func testAfterAPageWithHandwritingInItComesTheOtherPaper() async throws {
        for isInGroup in [false, true] {
            let session = try await openNotebook(try pageWrittenOnInAnotherApp(isInGroup: isInGroup))
            XCTAssertNil(try PDFPlainPaper.pageData(withPaperOf: try XCTUnwrap(session.document.page(at: 0))))
            try await session.addPageAtEnd(otherPaper: otherPaper)
            XCTAssertNotNil(try PDFPlainPaper.pageData(withPaperOf: try XCTUnwrap(session.document.page(at: 1))), "The new page is paper only.")
        }
    }

    func testEveryPaperOfGraphiteIsTakenForPaper() throws {
        for template in PaperTemplate.allCases {
            let data = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: template), pageCount: 1)
            let page = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
            XCTAssertNotNil(try PDFPlainPaper.pageData(withPaperOf: page), "\(template)")
            XCTAssertTrue(PDFPlainPaper.isPaperOnly(page), "\(template)")
        }
    }

    /// Ruled lines and a wave drawn over them, in the page itself or in a group of its own.
    private func pageWrittenOnInAnotherApp(isInGroup: Bool) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 600, height: 800)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        for row in 1..<20 {
            context.move(to: CGPoint(x: 0, y: row * 40))
            context.addLine(to: CGPoint(x: 600, y: row * 40))
        }
        context.strokePath()
        if isInGroup {
            context.setAlpha(0.5)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        context.move(to: CGPoint(x: 100, y: 400))
        for step in 1...60 { context.addLine(to: CGPoint(x: 100 + Double(step) * 6, y: 400 + 30 * sin(Double(step) / 3))) }
        context.strokePath()
        if isInGroup { context.endTransparencyLayer() }
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    private func slide(holdsPicture: Bool) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 960, height: 540)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        if holdsPicture {
            let bitmap = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            bitmap.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
            context.draw(try XCTUnwrap(bitmap.makeImage()), in: CGRect(x: 100, y: 100, width: 200, height: 200))
        } else {
            let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
            context.textPosition = CGPoint(x: 72, y: 300)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "A made-up slide", attributes: [.font: font])), context)
        }
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    // MARK: The zoom saved for writing

    func testTheWritingZoomIsKeptAndShownOnlyOnceSaved() throws {
        let suiteName = "PDFWritingZoom-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let writingZoom = PDFWritingZoom(defaults: defaults)
        XCTAssertNil(writingZoom.scale)
        defaults.set(true, forKey: PDFWritingZoom.showsWhenWritingStartsKey)
        XCTAssertFalse(writingZoom.showsWhenWritingStarts, "With no zoom saved there is none to show.")
        writingZoom.save(1.5)
        XCTAssertEqual(PDFWritingZoom(defaults: defaults).scale, 1.5)
        XCTAssertTrue(writingZoom.showsWhenWritingStarts)
        writingZoom.save(.nan)
        writingZoom.save(0)
        XCTAssertEqual(writingZoom.scale, 1.5, "A number that is no zoom is not saved.")
        XCTAssertEqual(PDFWritingZoom.title(of: 1.5), 1.5.formatted(.percent.precision(.fractionLength(0))))
    }

    // MARK: The sides of a crop

    func testAHandleOfACropMovesOnlyItsOwnSides() {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 300)
        func cropped(_ sides: CropFrameSides, by translation: CGPoint) -> CGRect {
            sides.cropping(frame, byDragging: translation, minimumSideLength: 20, within: frame)
        }
        XCTAssertEqual(cropped(.bottom, by: CGPoint(x: 40, y: -120)), CGRect(x: 100, y: 100, width: 200, height: 180), "Only the bottom edge moves up.")
        XCTAssertEqual(cropped(.top, by: CGPoint(x: 40, y: 50)), CGRect(x: 100, y: 150, width: 200, height: 250))
        XCTAssertEqual(cropped(.left, by: CGPoint(x: 40, y: 50)), CGRect(x: 140, y: 100, width: 160, height: 300))
        XCTAssertEqual(cropped(.right, by: CGPoint(x: -40, y: 50)), CGRect(x: 100, y: 100, width: 160, height: 300))
        XCTAssertEqual(cropped([.bottom, .right], by: CGPoint(x: -40, y: -50)), CGRect(x: 100, y: 100, width: 160, height: 250))
        XCTAssertEqual(cropped(.bottom, by: CGPoint(x: 0, y: 500)), frame, "Never past the picture.")
        XCTAssertEqual(cropped(.bottom, by: CGPoint(x: 0, y: -500)).height, 20, "Never smaller than the least side.")
    }
}
