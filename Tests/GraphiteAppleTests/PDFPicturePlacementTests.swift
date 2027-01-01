/**
 * File: PDFPicturePlacementTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Where a page's pictures are, read without the pictures: the same place, turn and section as the whole
 *              picture tells, in the open document and in a saved file, and no picture decoded for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteApple

final class PDFPicturePlacementTests: XCTestCase {
    private func imageData(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        return try ImageEncoding.pngData(from: XCTUnwrap(context.makeImage()))
    }

    private func blankDocument() throws -> PDFDocument {
        let pageData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: pageData as Data))
    }

    private func pictures() throws -> [PDFPicture] {
        [PDFPicture(imageData: try imageData(width: 40, height: 20), bounds: CGRect(x: 20, y: 30, width: 100, height: 50), quarterTurns: 0),
         PDFPicture(imageData: try imageData(width: 60, height: 20), bounds: CGRect(x: 60, y: 50, width: 120, height: 40), quarterTurns: 3, rotationRadians: 0.6),
         PDFPicture(imageData: try imageData(width: 20, height: 20), bounds: CGRect(x: 200, y: 400, width: 80, height: 80), quarterTurns: 1,
                    sectionLinkAddress: "obsidian://open?vault=Vault&file=Note%23Section", sectionTextDigest: "digest")]
    }

    func testAPlacementTellsWhatTheWholePictureDoesInTheOpenDocumentAndInASavedFile() throws {
        let edits = try pictures().map { picture in PDFEdit.addPicture(page: 0, picture: picture) }
        let openDocument = try blankDocument()
        for edit in edits { try PDFPageManager.apply(edit, to: openDocument) }
        let writtenDocument = try blankDocument()
        try PDFPageManager.replay(edits, on: writtenDocument)
        let savedDocument = try XCTUnwrap(PDFDocument(data: XCTUnwrap(writtenDocument.dataRepresentation())))
        for (label, document) in [("open", openDocument), ("saved", savedDocument)] {
            let page = try XCTUnwrap(document.page(at: 0))
            let pictures = PDFPageManager.pictures(on: page), placements = PDFPageManager.picturePlacements(on: page)
            XCTAssertEqual(pictures.count, 3, label)
            XCTAssertEqual(placements.map(\.name), pictures.map(\.name), label)
            XCTAssertEqual(placements.map(\.bounds), pictures.map(\.bounds), label)
            XCTAssertEqual(placements.map(\.annotationBounds), pictures.map(\.annotationBounds), label)
            XCTAssertEqual(placements.map(\.quarterTurns), [0, 3, 1], label)
            XCTAssertEqual(placements.map(\.rotationRadians), pictures.map(\.rotationRadians), label)
            XCTAssertEqual(placements.map(\.sectionLinkAddress), pictures.map(\.sectionLinkAddress), label)
            XCTAssertEqual(placements.map(\.sectionTextDigest), [nil, nil, "digest"], label)
            for point in stride(from: 0.0, through: 400, by: 10).flatMap({ x in stride(from: 0.0, through: 600, by: 10).map { y in CGPoint(x: x, y: y) } }) {
                XCTAssertEqual(placements.map { placement in placement.contains(point) }, pictures.map { picture in picture.contains(point) }, "\(label) \(point)")
            }
            XCTAssertEqual(PDFPageManager.picture(named: pictures[1].name, on: page), pictures[1], label)
            XCTAssertNil(PDFPageManager.picture(named: "another", on: page), label)
        }
    }

    func testAPlacementDoesNotDecodeThePicture() throws {
        let document = try blankDocument()
        let picture = try XCTUnwrap(pictures().first)
        try PDFPageManager.apply(.addPicture(page: 0, picture: picture), to: document)
        let page = try XCTUnwrap(document.page(at: 0)), annotation = try XCTUnwrap(page.annotations.first)
        // Text that is no picture: only what decodes it can tell.
        annotation.setValue(PDFPicture.storedImagePrefix + "not a picture!", forAnnotationKey: PDFPageManager.pictureKey)
        XCTAssertNil(PDFPicture(annotation: annotation))
        XCTAssertEqual(PDFPageManager.picturePlacements(on: page).map(\.bounds), [picture.bounds])
    }

    func testOtherAnnotationsAndPicturesNotWrittenByGraphiteHaveNoPlacement() throws {
        let document = try blankDocument(), page = try XCTUnwrap(document.page(at: 0))
        page.addAnnotation(PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 50), forType: .stamp, withProperties: nil))
        page.addAnnotation(PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 50), forType: .square, withProperties: nil))
        XCTAssertEqual(PDFPageManager.picturePlacements(on: page), [])
        try PDFPageManager.apply(.addPicture(page: 0, picture: XCTUnwrap(pictures().first)), to: document)
        let annotation = try XCTUnwrap(page.annotations.last)
        annotation.setValue("another reader's text", forAnnotationKey: PDFPageManager.pictureKey)
        XCTAssertEqual(PDFPageManager.picturePlacements(on: page), [])
    }
}
