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

    /// Another app that crops a page moves its top-left corner, from which the drawing kept for editing counts: the ink was
    /// shown beside where it is, by as much as was cut off, and the next stroke was saved beside where it was drawn.
    func testInkOfAPageAnotherAppCroppedIsReadBackWhereItIsOnThePage() throws {
        let document = try blankDocument()
        let page = try XCTUnwrap(document.page(at: 0))
        let strokes = [stroke(.pen, atHeight: 60, creationSeconds: 100), stroke(.pen, atHeight: 140, creationSeconds: 200)]
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let wholePage = try PageCoordinates(cropBox: CGRect(origin: .zero, size: Self.pageSize), overlaySize: Self.pageSize)
        try PDFPageManager.apply(.updateInk(tracker.update(for: PKDrawing(strokes: strokes), pageIndex: 0, coordinates: wholePage)), to: document,
                                 drawsInkOutlines: true)
        // 30 points cut off at the left, 20 at the top.
        let cropBox = CGRect(x: 30, y: 10, width: 250, height: 170)
        page.setBounds(cropBox, for: .cropBox)

        let croppedDocument = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation())))
        let croppedPage = try XCTUnwrap(croppedDocument.page(at: 0))
        var restored = try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: croppedPage))))
        let firstPoints = restored.drawing.strokes.compactMap { stroke in stroke.path.first?.location.applying(stroke.transform) }
        XCTAssertEqual(firstPoints.map(\.x), [10, 10])
        XCTAssertEqual(firstPoints.map(\.y), [40, 120])

        // The ink on the page is left as it is, and with the next stroke the drawing is kept where it now is.
        let added = stroke(.pen, atHeight: 100, creationSeconds: 300)
        let croppedCoordinates = try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size)
        let drawing = PKDrawing(strokes: restored.drawing.strokes + [added])
        let update = restored.tracker.update(for: drawing, pageIndex: 0, coordinates: croppedCoordinates)
        XCTAssertEqual(update.addedStrokes.count, 1)
        XCTAssertEqual(update.removal, .strokes([]))
        try PDFPageManager.apply(.updateInk(update), to: croppedDocument, drawsInkOutlines: true)
        let rereadPage = try XCTUnwrap(PDFDocument(data: XCTUnwrap(croppedDocument.dataRepresentation()))?.page(at: 0))
        let reread = try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: rereadPage))))
        XCTAssertEqual(reread.drawing.strokes.compactMap { stroke in stroke.path.first?.location.applying(stroke.transform) }.map(\.y), [40, 120, 100])
    }

    /// Versions of Graphite that showed the ink of a cropped page beside where it is went on writing on it: the strokes
    /// written since are where they belong, in the same drawing, and must not move with the earlier ones.
    func testInkWrittenAfterTheCropStaysWhenTheEarlierInkIsMoved() throws {
        let document = try blankDocument()
        let page = try XCTUnwrap(document.page(at: 0))
        let earlier = [stroke(.pen, atHeight: 60, creationSeconds: 100), stroke(.pen, atHeight: 140, creationSeconds: 200)]
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let wholePage = try PageCoordinates(cropBox: CGRect(origin: .zero, size: Self.pageSize), overlaySize: Self.pageSize)
        try PDFPageManager.apply(.updateInk(tracker.update(for: PKDrawing(strokes: earlier), pageIndex: 0, coordinates: wholePage)), to: document,
                                 drawsInkOutlines: true)
        let cropBox = CGRect(x: 30, y: 10, width: 250, height: 170)
        page.setBounds(cropBox, for: .cropBox)
        let added = stroke(.pen, atHeight: 100, creationSeconds: 300)
        let croppedCoordinates = try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size)
        try PDFPageManager.apply(.updateInk(tracker.update(for: PKDrawing(strokes: earlier + [added]), pageIndex: 0, coordinates: croppedCoordinates)),
                                 to: document, drawsInkOutlines: true)

        let rereadPage = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation()))?.page(at: 0))
        let restored = try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: rereadPage))))
        let firstPoints = restored.drawing.strokes.compactMap { stroke in stroke.path.first?.location.applying(stroke.transform) }
        let addedStart = try XCTUnwrap(added.path.first?.location)
        XCTAssertEqual(firstPoints.map(\.x), [addedStart.x - 30, addedStart.x - 30, addedStart.x])
        XCTAssertEqual(firstPoints.map(\.y), [40, 120, 100])
    }

    /// Ink written on a page that was cropped already is where it belongs.
    func testInkWrittenOnACroppedPageIsReadBackAsItWasDrawn() throws {
        let document = try blankDocument()
        let cropBox = CGRect(x: 30, y: 10, width: 250, height: 170)
        try XCTUnwrap(document.page(at: 0)).setBounds(cropBox, for: .cropBox)
        let drawn = stroke(.pen, atHeight: 60, creationSeconds: 100)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let update = tracker.update(for: PKDrawing(strokes: [drawn]), pageIndex: 0,
                                    coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size))
        try PDFPageManager.apply(.updateInk(update), to: document, drawsInkOutlines: true)
        let page = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation()))?.page(at: 0))
        let restored = try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: page))))
        XCTAssertEqual(restored.drawing.strokes.map(PDFStrokeFingerprint.init(stroke:)), [PDFStrokeFingerprint(stroke: drawn)])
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
