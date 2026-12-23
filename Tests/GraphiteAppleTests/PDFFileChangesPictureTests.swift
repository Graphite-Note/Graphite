/**
 * File: PDFFileChangesPictureTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Comparing two versions of a PDF whose page holds a picture or a figure: one drawn again at the same size is a
 *              changed page, and a file PDFKit wrote again with a mark on one page is not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation
@testable import GraphiteApple
import GraphiteTestSupport
import PDFKit
import XCTest

final class PDFFileChangesPictureTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try TemporaryVault.make(prefix: "PDFFileChangesPicture", for: self).root
    }

    /// A plot made again at the same size: the page's own drawing still only says "draw the picture here".
    func testAPictureMadeAgainAtTheSameSizeIsAChangedPage() throws {
        let original = try writePDF(named: "Original", contents: .picture(red: 0.2))
        let changed = try writePDF(named: "Changed", contents: .picture(red: 0.9))
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    /// Two versions of a plot start with the same white margin.
    func testAPictureThatDiffersOnlyAtItsEndIsAChangedPage() throws {
        let original = try writePDF(named: "Original", contents: .picture(red: 0.2))
        let changed = try writePDF(named: "Changed", contents: .pictureWithAnotherLastRow(red: 0.2))
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    /// The same for a figure kept as a drawing of its own, as LaTeX places a PDF figure.
    func testAFigureDrawnAgainAtTheSameSizeIsAChangedPage() throws {
        let original = try writePDF(named: "Original", contents: .figure(lineEnd: CGPoint(x: 150, y: 100)))
        let changed = try writePDF(named: "Changed", contents: .figure(lineEnd: CGPoint(x: 150, y: 170)))
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    func testPicturesAndFiguresPDFKitWroteAgainCompareEqual() throws {
        for contents in [PageContents.picture(red: 0.2), .figure(lineEnd: CGPoint(x: 150, y: 100))] {
            let original = try writePDF(named: "Original", contents: contents)
            let marked = directory.appendingPathComponent("Marked.pdf")
            let document = try XCTUnwrap(PDFDocument(url: original))
            let highlight = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .highlight, withProperties: nil)
            try XCTUnwrap(document.page(at: 1)).addAnnotation(highlight)
            XCTAssertTrue(document.write(to: marked))
            XCTAssertEqual(PDFFileComparison.change(from: original, to: marked), .annotations(onPages: [1]))
        }
    }

    // MARK: Pictures stored in equally many bytes

    private static let firstRow = "AAAAAAAAAAAAAAAA", secondRow = "BBBBBBBBBBBBBBBB", thirdRow = "CCCCCCCCCCCCCCCC"

    func testAPictureChangedAtTheSameStoredLengthIsAChangedPage() throws {
        let original = try writePicturePages(named: "Original", rows: [Self.firstRow, Self.secondRow])
        let changed = try writePicturePages(named: "Changed", rows: [Self.firstRow, Self.thirdRow])
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
        XCTAssertFalse(try picturesAreEqualWithoutDecompressing(original, changed))
    }

    /// Both files store the same bytes: only decoding tells which page shows which picture.
    func testPicturesOfEqualStoredLengthThatChangedPlacesAreChangedPages() throws {
        let original = try writePicturePages(named: "Original", rows: [Self.firstRow, Self.secondRow])
        let changed = try writePicturePages(named: "Changed", rows: [Self.secondRow, Self.firstRow])
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    func testPicturesStoredInAnotherOrderCompareEqual() throws {
        for writesLengthApart in [false, true] {
            let original = try writePicturePages(named: "Original", rows: [Self.firstRow, Self.secondRow], writesLengthApart: writesLengthApart)
            let reordered = try writePicturePages(named: "Reordered", rows: [Self.firstRow, Self.secondRow], storesLastPictureFirst: true)
            XCTAssertEqual(PDFFileComparison.change(from: original, to: reordered), .annotations(onPages: []))
            XCTAssertTrue(try picturesAreEqualWithoutDecompressing(original, reordered), "Settled by the stored bytes")
        }
    }

    func testEqualStoredBytesReadAnotherWayAreAChangedPage() throws {
        let original = try writePicturePages(named: "Original", rows: [Self.firstRow, Self.firstRow])
        let changed = try writePicturePages(named: "Changed", rows: [Self.firstRow, Self.firstRow], filter: "/Filter /ASCIIHexDecode ")
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    private func picturesAreEqualWithoutDecompressing(_ oldLocation: URL, _ newLocation: URL) throws -> Bool {
        var comparison = PDFPictureComparison(oldFile: try XCTUnwrap(PDFFileFingerprint(location: oldLocation)),
                                              newFile: try XCTUnwrap(PDFFileFingerprint(location: newLocation)), decompressedByteLimit: 0)
        return comparison.picturesAreEqual()
    }

    /// Two pages with a picture each, one row of 16 gray pixels stored as it is.
    private func writePicturePages(named name: String, rows: [String], filter: String = "", storesLastPictureFirst: Bool = false,
                                   writesLengthApart: Bool = false) throws -> URL {
        let pageContent = "q 100 0 0 100 0 0 cm /Picture Do Q"
        let pictureNumbers = storesLastPictureFirst ? [7, 6] : [6, 7]
        let pages = pictureNumbers.map { pictureNumber in
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 5 0 R /Resources << /XObject << /Picture \(pictureNumber) 0 R >> >> >>"
        }
        let pictures = (storesLastPictureFirst ? rows.reversed() : rows).map { row in
            "<< /Type /XObject /Subtype /Image /Width 16 /Height 1 /BitsPerComponent 8 /ColorSpace /DeviceGray \(filter)"
                + "/Length \(writesLengthApart ? "8 0 R" : "16") >>\nstream\n\(row)\nendstream"
        }
        let location = directory.appendingPathComponent(name + ".pdf")
        try write(objects: ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>"] + pages
            + ["<< /Length \(pageContent.utf8.count) >>\nstream\n\(pageContent)\nendstream"] + pictures + ["16"], to: location)
        return location
    }

    private enum PageContents {
        case picture(red: Double)
        case pictureWithAnotherLastRow(red: Double)
        case figure(lineEnd: CGPoint)
    }

    /// Two pages, each with the same contents.
    private func writePDF(named name: String, contents: PageContents) throws -> URL {
        let location = directory.appendingPathComponent(name + ".pdf")
        switch contents {
        case .picture(let red): try writePicture(red: red, to: location)
        case .pictureWithAnotherLastRow(let red): try writePicture(red: red, hasAnotherLastRow: true, to: location)
        case .figure(let lineEnd): try writeFigure(lineEnd: lineEnd, to: location)
        }
        return location
    }

    private func writePicture(red: Double, hasAnotherLastRow: Bool = false, to location: URL) throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let pictureContext = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        pictureContext.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
        pictureContext.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        if hasAnotherLastRow {
            pictureContext.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            pictureContext.fill(CGRect(x: 0, y: 0, width: 64, height: 1))
        }
        let picture = try XCTUnwrap(pictureContext.makeImage())
        var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 200)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for _ in 0..<2 {
            context.beginPDFPage(nil)
            context.draw(picture, in: CGRect(x: 50, y: 50, width: 100, height: 100))
            context.endPDFPage()
        }
        context.closePDF()
    }

    /// Written by hand: Core Graphics copies a page drawn into another one, and never makes it a form XObject.
    private func writeFigure(lineEnd: CGPoint, to location: URL) throws {
        let pageContent = "q 1 0 0 1 0 0 cm /Figure Do Q"
        let figureContent = "20 20 m \(Int(lineEnd.x)) \(Int(lineEnd.y)) l S"
        let page = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 5 0 R /Resources << /XObject << /Figure 6 0 R >> >> >>"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
            page,
            page,
            "<< /Length \(pageContent.utf8.count) >>\nstream\n\(pageContent)\nendstream",
            "<< /Type /XObject /Subtype /Form /BBox [0 0 200 200] /Length \(figureContent.utf8.count) >>\nstream\n\(figureContent)\nendstream"
        ]
        try write(objects: objects, to: location)
    }

    /// Writes a PDF of these objects, numbered from 1; the first is the catalog.
    private func write(objects: [String], to location: URL) throws {
        var fileText = "%PDF-1.4\n"
        var objectOffsets: [Int] = []
        for (objectIndex, object) in objects.enumerated() {
            objectOffsets.append(fileText.utf8.count)
            fileText += "\(objectIndex + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = fileText.utf8.count
        fileText += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        fileText += objectOffsets.map { offset in String(format: "%010d 00000 n \n", offset) }.joined()
        fileText += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        try Data(fileText.utf8).write(to: location)
    }
}
