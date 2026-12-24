/**
 * File: PDFTapeTests.swift
 * ------------------------
 * Layer: Tests
 * Description: Tape as it is written into a PDF: a standard filled `/Square` or thick `/Line` other applications draw covering, read
 *              back as tape, stacked over what it hides, and drawn as a dashed edge only while a shown document has it uncovered.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple

final class PDFTapeTests: XCTestCase {
    private let blue = PDFTextColor(red: 0, green: 0, blue: 1)
    /// Where the page's black block is, which the tests hide.
    private static let answer = CGRect(x: 100, y: 300, width: 80, height: 20)

    /// A page of 400 by 600 points with a black block at `answer`.
    private func documentData(rotation: Int = 0) throws -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: data)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(Self.answer)
        context.endPDFPage()
        context.closePDF()
        guard rotation != 0 else { return data as Data }
        let document = try XCTUnwrap(PDFDocument(data: data as Data))
        try XCTUnwrap(document.page(at: 0)).rotation = rotation
        return try XCTUnwrap(document.dataRepresentation())
    }

    private func strip(name: String = "tape-1") -> PDFShape {
        var strip = PDFShape.tape(from: CGPoint(x: 90, y: 310), to: CGPoint(x: 190, y: 310), color: blue)
        strip.name = name
        return strip
    }

    private func documentWithTape(_ shape: PDFShape, rotation: Int = 0) throws -> Data {
        let document = try XCTUnwrap(PDFDocument(data: try documentData(rotation: rotation)))
        try PDFPageManager.apply(.addShape(page: 0, shape: shape), to: document)
        return try XCTUnwrap(document.dataRepresentation())
    }

    /// The colour a page draws at a point of its own space.
    private func color(at point: CGPoint, on page: PDFPage) throws -> (red: Int, green: Int, blue: Int) {
        let bounds = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let width = Int(turned ? bounds.height : bounds.width), height = Int(turned ? bounds.width : bounds.height)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let shown = point.applying(page.transform(for: .cropBox))
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            page.draw(with: .cropBox, to: context)
        }
        let offset = ((height - 1 - Int(shown.y)) * width + Int(shown.x)) * 4
        return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
    }

    // MARK: The strip a drag lays

    func testADragAlongALineLaysAStripAsHighAsALineOfText() {
        let strip = PDFShape.tape(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 250, y: 300), color: blue)
        XCTAssertTrue(strip.isTape)
        XCTAssertEqual(strip.kind, .rectangle)
        XCTAssertEqual(strip.boxRectangle, CGRect(x: 100, y: 292, width: 150, height: 16), "It grows evenly about the drag.")
        XCTAssertEqual(strip.tapeColor, blue)
        XCTAssertTrue(strip.hasVisibleSize)
    }

    func testADragAcrossAnAreaLaysItsBoxInAnyDirection() {
        let strip = PDFShape.tape(from: CGPoint(x: 250, y: 200), to: CGPoint(x: 100, y: 300), color: blue)
        XCTAssertEqual(strip.boxRectangle, CGRect(x: 100, y: 200, width: 150, height: 100))
    }

    func testATapLaysNoTape() {
        XCTAssertFalse(PDFShape.tape(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 102, y: 301), color: blue).hasVisibleSize)
    }

    func testAStripAlongASegmentIsARectangleWhenLevelOrUprightAndAThickLineWhenSlanted() {
        let level = PDFShape.tapeStrip(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 200, y: 300), thickness: 20, color: blue)
        XCTAssertEqual(level.kind, .rectangle)
        XCTAssertEqual(level.boxRectangle, CGRect(x: 100, y: 290, width: 100, height: 20))
        let upright = PDFShape.tapeStrip(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 100, y: 200), thickness: 20, color: blue)
        XCTAssertEqual(upright.boxRectangle, CGRect(x: 90, y: 200, width: 20, height: 100))
        let slanted = PDFShape.tapeStrip(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 200, y: 340), thickness: 20, color: blue)
        XCTAssertEqual(slanted.kind, .line)
        XCTAssertEqual(slanted.lineWidth, 20)
        XCTAssertTrue(slanted.contains(CGPoint(x: 150, y: 325), tolerance: 0), "The whole width of a slanted strip is the strip.")
        XCTAssertFalse(slanted.contains(CGPoint(x: 150, y: 345), tolerance: 0))
    }

    func testRecolouringKeepsThePlace() {
        let green = PDFTextColor(red: 0, green: 1, blue: 0)
        let recolored = strip().recoloringTape(green)
        XCTAssertEqual(recolored.boxRectangle, strip().boxRectangle)
        XCTAssertEqual(recolored.fillColor, green)
        XCTAssertEqual(recolored.borderColor, green)
        XCTAssertTrue(recolored.isTape)
    }

    // MARK: The file

    func testTapeIsAStandardAnnotationWithAnAppearanceAndIsReadBackAsTape() throws {
        let slanted = PDFShape(name: "tape-2", kind: .line, start: CGPoint(x: 50, y: 100), end: CGPoint(x: 150, y: 140), borderColor: blue, lineWidth: 18,
                               isTape: true)
        for (shape, subtype) in [(strip(), "Square"), (slanted, "Line")] {
            let written = try documentWithTape(shape)
            try PDFAnnotationDictionaryReading.withAnnotationDictionaries(in: written) { dictionaries in
                let annotation = try XCTUnwrap(dictionaries.first)
                XCTAssertEqual(dictionaries.count, 1)
                XCTAssertEqual(PDFAnnotationDictionaryReading.name("Subtype", in: annotation), subtype)
                XCTAssertTrue(PDFAnnotationDictionaryReading.hasKey("AP", in: annotation), "Readers that draw only appearances show it.")
                XCTAssertTrue(PDFAnnotationDictionaryReading.hasKey("GraphiteTape", in: annotation))
            }
            let readBack = try XCTUnwrap(try XCTUnwrap(PDFDocument(data: written)?.page(at: 0)).annotations.compactMap(PDFShape.init(annotation:)).first)
            XCTAssertTrue(readBack.isTape)
            XCTAssertEqual(readBack.name, shape.name)
            XCTAssertEqual(readBack.kind, shape.kind)
            XCTAssertEqual(readBack.tapeColor, blue)
            if shape.kind == .rectangle { XCTAssertEqual(readBack.boxRectangle, shape.boxRectangle) }
            XCTAssertEqual(readBack.lineWidth, shape.lineWidth, accuracy: 0.01)
        }
    }

    func testAnOrdinaryShapeIsNoTape() throws {
        let shape = PDFShape(name: "box", kind: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50), borderColor: blue, fillColor: blue, lineWidth: 1)
        let page = try XCTUnwrap(PDFDocument(data: try documentWithTape(shape))?.page(at: 0))
        XCTAssertEqual(page.annotations.compactMap(PDFShape.init(annotation:)).map(\.isTape), [false])
        XCTAssertEqual(page.annotations.map(PDFShape.isTape), [false])
    }

    /// Another application opens the file without Graphite's delegate, as this plain document does.
    func testAnotherApplicationDrawsTheTapeCovering() throws {
        let page = try XCTUnwrap(PDFDocument(data: try documentWithTape(strip()))?.page(at: 0))
        let hidden = try color(at: CGPoint(x: 140, y: 310), on: page)
        XCTAssertGreaterThan(hidden.blue, 200, "The tape's blue, not the black under it.")
        XCTAssertLessThan(hidden.red, 60)
        let beside = try color(at: CGPoint(x: 140, y: 200), on: page)
        XCTAssertGreaterThan(beside.red, 250, "The page beside it is as it was.")
    }

    func testTapeLiesOverTheInkAndIsArrangedAsAShape() throws {
        let document = try XCTUnwrap(PDFDocument(data: try documentData()))
        let stroke = PortableInkStroke(name: "ink-A", segments: [[CGPoint(x: 100, y: 310), CGPoint(x: 180, y: 310)]], width: 2, red: 0, green: 0, blue: 0,
                                       alpha: 1, outline: nil)
        try PDFPageManager.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke],
                                                         editableRecord: nil)), to: document)
        try PDFPageManager.apply(.addShape(page: 0, shape: strip()), to: document)
        let page = try XCTUnwrap(document.page(at: 0))
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Ink", "Square"])
        // An object passes the ink only to pass another object, so the ink is what moves here (invariant M-15).
        try PDFPageManager.apply(.arrangeInk(page: 0, .bringToFront), to: document)
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Square", "Ink"])
        XCTAssertTrue(PDFShape.isTape(try XCTUnwrap(page.annotations.first)), "It stays tape.")
    }

    private func updatingInk(removal: PDFInkUpdate.Removal, adding names: [String]) -> PDFEdit {
        let strokes = names.map { name in
            PortableInkStroke(name: name, segments: [[CGPoint(x: 100, y: 310), CGPoint(x: 180, y: 310)]], width: 6, red: 1, green: 0, blue: 0, alpha: 1,
                              outline: nil)
        }
        return .updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: removal, addedStrokes: strokes, editableRecord: nil))
    }

    func testTheFirstStrokeOfAPageGoesUnderItsTapeAlsoAfterAllInkWasErased() throws {
        let document = try XCTUnwrap(PDFDocument(data: try documentWithTape(strip())))
        let page = try XCTUnwrap(document.page(at: 0))
        try PDFPageManager.apply(updatingInk(removal: .strokes([]), adding: ["ink-A"]), to: document)
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Ink", "Square"], "The tape still hides what is written there.")

        try PDFPageManager.apply(updatingInk(removal: .entireGroup, adding: []), to: document)
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Square"])
        try PDFPageManager.apply(updatingInk(removal: .strokes([]), adding: ["ink-B"]), to: document)
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Ink", "Square"])

        let written = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation()))?.page(at: 0))
        let hidden = try color(at: CGPoint(x: 140, y: 310), on: written)
        XCTAssertGreaterThan(hidden.blue, 200, "In the file as well.")
        XCTAssertLessThan(hidden.red, 60)
    }

    // MARK: Uncovering

    private func shownDocument(_ data: Data) throws -> PDFShownDocument {
        let document = try XCTUnwrap(PDFShownDocument(data: data))
        PDFPageManager.prepareForDisplay(document)
        return document
    }

    func testAnUncoveredStripShowsWhatItHidAndCoversAgain() throws {
        for rotation in [0, 90] {
            let document = try shownDocument(try documentWithTape(strip(), rotation: rotation))
            let page = try XCTUnwrap(document.page(at: 0))
            let tape = try XCTUnwrap(page.annotations.first)
            let middle = CGPoint(x: 140, y: 310)
            XCTAssertFalse(tape.isUncoveredTape, "A strip covers when the PDF is opened.")
            XCTAssertGreaterThan(try color(at: middle, on: page).blue, 200)

            document.tapeCovering.setUncovered(true, tape)
            XCTAssertTrue(tape.isUncoveredTape)
            XCTAssertLessThan(try color(at: middle, on: page).blue, 60, "Turned \(rotation)°: the black under it shows.")
            let edge = try (0...16).map { step in try color(at: CGPoint(x: 90.5, y: 302.5 + Double(step) * 0.9), on: page) }
            XCTAssertTrue(edge.contains { color in color.red < 200 && color.blue > color.red }, "Turned \(rotation)°: a dashed edge shows where the strip is.")

            document.tapeCovering.setUncovered(false, tape)
            XCTAssertGreaterThan(try color(at: middle, on: page).blue, 200)
        }
    }

    func testAKeptPictureOfAPageShowsAnUncoveredStripCovering() throws {
        let document = try shownDocument(try documentWithTape(strip()))
        let page = try XCTUnwrap(document.page(at: 0))
        document.tapeCovering.setUncovered(true, try XCTUnwrap(page.annotations.first))
        let middle = CGPoint(x: 140, y: 310)
        XCTAssertGreaterThan(try PDFTapeCovering.drawingEveryStripCovering(of: page) { try color(at: middle, on: page) }.blue, 200)
        XCTAssertLessThan(try color(at: middle, on: page).blue, 60, "It is uncovered on screen as before.")
    }

    func testAnUncoveredSlantedStripShowsWhatItHid() throws {
        let slanted = PDFShape(name: "tape-2", kind: .line, start: CGPoint(x: 90, y: 300), end: CGPoint(x: 190, y: 320), borderColor: blue, lineWidth: 24,
                               isTape: true)
        let document = try shownDocument(try documentWithTape(slanted))
        let page = try XCTUnwrap(document.page(at: 0))
        XCTAssertGreaterThan(try color(at: CGPoint(x: 140, y: 310), on: page).blue, 200)
        document.tapeCovering.setUncovered(true, try XCTUnwrap(page.annotations.first))
        XCTAssertLessThan(try color(at: CGPoint(x: 140, y: 310), on: page).blue, 60)
    }

    func testOnlyTapeOfAShownDocumentCanBeUncovered() throws {
        let shape = PDFShape(name: "box", kind: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50), borderColor: blue, fillColor: blue, lineWidth: 1)
        let document = try shownDocument(try documentWithTape(shape))
        let square = try XCTUnwrap(document.page(at: 0)?.annotations.first)
        document.tapeCovering.setUncovered(true, square)
        XCTAssertFalse(square.isUncoveredTape, "An ordinary shape is always drawn.")
        let written = try XCTUnwrap(PDFDocument(data: try documentWithTape(strip()))?.page(at: 0)?.annotations.first)
        XCTAssertFalse(written.isUncoveredTape, "A document that is written has no uncovered strips.")
    }
}
