/**
 * File: PDFMonolineInkTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A stroke drawn with monoline ink on a PDF page is read back from the file as monoline ink, as the same
 *              stroke the undo history recorded, though PencilKit's archive of the drawing gives it back as pen ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import XCTest
import PDFKit
import PencilKit
import GraphiteCore
@testable import GraphiteApple

final class PDFMonolineInkTests: XCTestCase {
    private static let pageSize = CGSize(width: 300, height: 200)

    private func blankDocument() throws -> PDFDocument {
        let pageData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: pageData as Data))
    }

    private func stroke(_ inkType: PKInk.InkType, atHeight height: CGFloat, creationSeconds: TimeInterval) -> PKStroke {
        let points = (0...12).map { step in
            PKStrokePoint(location: CGPoint(x: 40 + CGFloat(step) * 15, y: height), timeOffset: TimeInterval(step) / 60, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(inkType, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: creationSeconds)))
    }

    func testAMonolineStrokeIsReadBackFromTheFileAsTheMonolineStrokeThatWasDrawn() throws {
        let document = try blankDocument()
        let monoline = stroke(.monoline, atHeight: 60, creationSeconds: 100)
        let pen = stroke(.pen, atHeight: 140, creationSeconds: 200)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let update = tracker.update(for: PKDrawing(strokes: [monoline, pen]), pageIndex: 0,
                                    coordinates: try PageCoordinates(cropBox: CGRect(origin: .zero, size: Self.pageSize), overlaySize: Self.pageSize))
        XCTAssertEqual(update.addedStrokes.map(\.isMonoline), [true, false])
        try PDFPageManager.apply(.updateInk(update), to: document, drawsInkOutlines: true)
        let annotations = try XCTUnwrap(document.page(at: 0)).annotations
        XCTAssertEqual(annotations.filter { annotation in annotation.value(forAnnotationKey: PDFPageManager.inkMonolineKey) != nil }.count, 1,
                       "Only the monoline stroke's annotation says so.")

        let reread = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation())))
        let group = try XCTUnwrap(PDFInkGroups.editableGroup(on: XCTUnwrap(reread.page(at: 0))))
        XCTAssertEqual(group.monolineStrokeNames.count, 1)
        let restored = try XCTUnwrap(PDFPageInkTracker.restoring(group))
        XCTAssertEqual(restored.drawing.strokes.map(\.ink.inkType), [.monoline, .pen])
        XCTAssertEqual(restored.drawing.strokes.map(PDFStrokeFingerprint.init(stroke:)), [monoline, pen].map(PDFStrokeFingerprint.init(stroke:)),
                       "The steps of the undo history that recorded the strokes still find them.")
    }

    /// What PencilKit's archive gives back on iPadOS 27.2: the monoline stroke as pen ink. Only the strokes named as monoline
    /// get their ink again, with everything else of theirs.
    func testOnlyTheStrokesNamedAsMonolineGetMonolineInkAgain() throws {
        let drawn = stroke(.monoline, atHeight: 60, creationSeconds: 100)
        let archivedAsPen = PKStroke(ink: PKInk(.pen, color: drawn.ink.color), path: drawn.path, transform: drawn.transform, mask: drawn.mask,
                                     randomSeed: drawn.randomSeed)
        let pen = stroke(.pen, atHeight: 140, creationSeconds: 200)
        let archived = PKDrawing(strokes: [archivedAsPen, pen])
        let restored = PDFPageInkTracker.withMonolineInkAgain(archived, strokeNames: ["first", "second"], monolineStrokeNames: ["first"])
        XCTAssertEqual(restored.strokes.map(\.ink.inkType), [.monoline, .pen])
        XCTAssertEqual(PDFStrokeFingerprint(stroke: restored.strokes[0]), PDFStrokeFingerprint(stroke: drawn))
        XCTAssertEqual(PDFPageInkTracker.withMonolineInkAgain(archived, strokeNames: ["first"], monolineStrokeNames: ["first"]).strokes.map(\.ink.inkType),
                       [.pen, .pen], "Names that do not match the strokes change nothing.")
    }
}
