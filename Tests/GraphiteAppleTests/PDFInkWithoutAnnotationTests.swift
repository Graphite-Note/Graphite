/**
 * File: PDFInkWithoutAnnotationTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Strokes an earlier version of Graphite saved with no annotation, though a narrow eraser had left their edges
 *              (HUNT-954): the next change to the page's ink writes them, and reading the page changes nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import PDFKit
import PencilKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore
@testable import GraphiteApple

@MainActor
final class PDFInkWithoutAnnotationTests: XCTestCase {
    private static let pageSize = CGSize(width: 300, height: 200)

    private func line(atHeight height: CGFloat, width: CGFloat, ink: PKInk.InkType = .pen, creationSeconds: TimeInterval) -> PKStroke {
        let points = (0...20).map { step in
            PKStrokePoint(location: CGPoint(x: 50 + CGFloat(step) * 10, y: height), timeOffset: TimeInterval(step) / 60,
                          size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: creationSeconds)))
    }

    /// What a two-point eraser drawn along the middle of the highlighter's line leaves: both edges, and nothing of the center line.
    private func edgesOfAHighlight() throws -> [PKStroke] {
        let highlight = line(atHeight: 60, width: 20, ink: .marker, creationSeconds: 100)
        var touch = PixelEraserTouch(drawing: PKDrawing(strokes: [highlight]), width: 2, shownBounds: CGRect(origin: .zero, size: Self.pageSize))
        touch.move(through: (0...40).map { step in CGPoint(x: 30 + CGFloat(step) * 6, y: 60) }, predicted: [])
        let strokes = try XCTUnwrap(touch.erasedDrawing()).strokes
        XCTAssertFalse(strokes.isEmpty)
        for stroke in strokes { XCTAssertTrue(PencilStrokeSampler.visibleSegments(of: stroke).isEmpty) }
        return strokes
    }

    /// A stroke whose mask is beside it, so nothing of it shows.
    private func erasedStroke() -> PKStroke {
        var stroke = line(atHeight: 140, width: 3, creationSeconds: 200)
        #if canImport(UIKit)
        stroke.mask = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        #else
        stroke.mask = NSBezierPath(rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        #endif
        return stroke
    }

    /// The page as the file of an earlier version gives it back: `namedStroke` has an annotation, the others have none.
    private func restoring(_ strokes: [PKStroke], namedStroke: PKStroke) throws -> (tracker: PDFPageInkTracker, drawing: PKDrawing) {
        let drawing = PKDrawing(strokes: strokes + [namedStroke])
        let record = PDFEditableInkRecord(drawingData: drawing.dataRepresentation(), strokeNames: strokes.map { _ in "" } + ["named"])
        let group = PDFEditableInkGroup(group: PDFInkGroups.defaultGroup, record: record)
        return try XCTUnwrap(PDFPageInkTracker.restoring(group))
    }

    private func coordinates() throws -> PageCoordinates {
        try PageCoordinates(cropBox: CGRect(origin: .zero, size: Self.pageSize), overlaySize: Self.pageSize)
    }

    func testTheNextStrokeOnThePageWritesTheInkAnEarlierVersionLeftOut() throws {
        let edges = try edgesOfAHighlight()
        var (tracker, drawing) = try restoring(edges, namedStroke: line(atHeight: 100, width: 3, creationSeconds: 300))
        let added = line(atHeight: 160, width: 3, creationSeconds: 400)

        XCTAssertNil(tracker.updateAppending(added, at: drawing.strokes.count, pageIndex: 0, coordinates: try coordinates()),
                     "The new stroke alone would leave the edges out again.")
        let strokes = drawing.strokes + [added]
        let update = tracker.update(for: PKDrawing(strokes: strokes), pageIndex: 0, coordinates: try coordinates())
        XCTAssertEqual(update.addedStrokes.count, edges.count + 1)
        XCTAssertEqual(update.removal, .strokes([]), "The stroke that has an annotation keeps it.")
        let names = try XCTUnwrap(update.editableRecord).strokeNames
        XCTAssertFalse(names.contains(""))
        XCTAssertEqual(names[edges.count], "named")

        // Written once: the next stroke is added alone.
        let last = line(atHeight: 180, width: 3, creationSeconds: 500)
        let lastUpdate = try XCTUnwrap(tracker.updateAppending(last, at: strokes.count, pageIndex: 0, coordinates: try coordinates()))
        XCTAssertEqual(lastUpdate.addedStrokes.count, 1)
    }

    /// Nothing of the stroke shows, so there is nothing to write, and strokes added to its page stay as quick as on any other.
    func testAStrokeWithNoInkLeftStaysWithoutAnnotation() throws {
        var (tracker, drawing) = try restoring([erasedStroke()], namedStroke: line(atHeight: 100, width: 3, creationSeconds: 300))
        let added = line(atHeight: 160, width: 3, creationSeconds: 400)
        let update = try XCTUnwrap(tracker.updateAppending(added, at: drawing.strokes.count, pageIndex: 0, coordinates: try coordinates()))
        XCTAssertEqual(update.addedStrokes.count, 1)
        let record = try XCTUnwrap(tracker.deferredEditableRecordUpdate(for: PKDrawing(strokes: drawing.strokes + [added]), pageIndex: 0)?.editableRecord)
        XCTAssertEqual(record.strokeNames.prefix(2), ["", "named"])
    }

    /// On a page another app cropped and turned since, the edges are written where the page has them, and Undo, Redo and
    /// saving between them neither write them again nor take them away.
    func testTheInkLeftOutIsWrittenOnceAndInItsPlaceOnACroppedPageThroughUndoAndRedo() throws {
        let edges = try edgesOfAHighlight()
        let pageData = NSMutableData()
        var pageBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &pageBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        var document = try XCTUnwrap(PDFDocument(data: pageData as Data))

        // As the earlier version wrote it: the record holds the edges, and only the pen's line has an annotation.
        var writingTracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let whole = writingTracker.update(for: PKDrawing(strokes: edges + [line(atHeight: 100, width: 3, creationSeconds: 300)]), pageIndex: 0, coordinates: try coordinates())
        let record = try XCTUnwrap(whole.editableRecord), penName = try XCTUnwrap(record.strokeNames.last)
        let formerRecord = PDFEditableInkRecord(drawingData: record.drawingData, strokeNames: edges.map { _ in "" } + [penName])
        try PDFPageManager.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: whole.group, removal: .strokes([]),
                                                         addedStrokes: whole.addedStrokes.filter { stroke in stroke.name == penName },
                                                         editableRecord: formerRecord)), to: document, drawsInkOutlines: true)
        let page = try XCTUnwrap(document.page(at: 0))
        page.setBounds(CGRect(x: 20, y: 15, width: 260, height: 170), for: .cropBox)
        page.rotation = 90

        func reread() throws -> (tracker: PDFPageInkTracker, drawing: PKDrawing) {
            document = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation())))
            return try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: XCTUnwrap(document.page(at: 0))))))
        }
        func write(_ drawing: PKDrawing, with tracker: PDFPageInkTracker) throws {
            var tracker = tracker
            let cropBox = try XCTUnwrap(document.page(at: 0)).bounds(for: .cropBox)
            let update = tracker.update(for: drawing, pageIndex: 0, coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size))
            try PDFPageManager.apply(.updateInk(update), to: document, drawsInkOutlines: true)
        }
        func assertEdgesAreWrittenOnce(strokeCount: Int, _ message: String) throws {
            let annotationBounds = try XCTUnwrap(document.page(at: 0)).annotations.map(\.bounds)
            XCTAssertEqual(annotationBounds.count, strokeCount, message)
            for edge in whole.addedStrokes where edge.name != penName {
                let place = PDFInkAnnotationFactory.annotationBounds(of: edge)
                XCTAssertEqual(annotationBounds.filter { bounds in abs(bounds.midX - place.midX) < 0.1 && abs(bounds.midY - place.midY) < 0.1 }.count, 1, message)
            }
        }

        let ink = try reread()
        let added = PKDrawing(strokes: ink.drawing.strokes + [line(atHeight: 150, width: 3, creationSeconds: 400)])
        let change = try XCTUnwrap(PencilDrawingChange(from: ink.drawing, to: added))
        try write(added, with: ink.tracker)
        try assertEdgesAreWrittenOnce(strokeCount: edges.count + 2, "With the next stroke.")
        for _ in 0..<2 {
            let drawn = try reread()
            try write(XCTUnwrap(change.reverting(drawn.drawing)), with: drawn.tracker)
            try assertEdgesAreWrittenOnce(strokeCount: edges.count + 1, "Undo.")
            let undone = try reread()
            try write(XCTUnwrap(change.reapplying(to: undone.drawing)), with: undone.tracker)
            try assertEdgesAreWrittenOnce(strokeCount: edges.count + 2, "Redo.")
        }
    }
}
