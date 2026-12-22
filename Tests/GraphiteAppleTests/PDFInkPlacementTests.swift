/**
 * File: PDFInkPlacementTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Ink of a PDF page that another app cropped again, showed whole again, or moved a stroke of, read back for
 *              editing where it is on the page; and ink nobody moved read back as it was drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import PDFKit
import PencilKit
import GraphiteCore
@testable import GraphiteApple

final class PDFInkPlacementTests: XCTestCase {
    private static let pageSize = CGSize(width: 500, height: 700)

    private func blankDocument() throws -> PDFDocument {
        let pageData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: pageData as Data))
    }

    /// A stroke that bends, so its ink reaches farther on one side of its line than on the other.
    private func stroke(_ inkType: PKInk.InkType = .pen, from start: CGPoint, width: CGFloat = 3, creationSeconds: TimeInterval) -> PKStroke {
        let points = (0...12).map { step -> PKStrokePoint in
            let bend: CGFloat = sin(CGFloat(step) / 3) * 20
            let pointWidth: CGFloat = step < 6 ? width * 0.7 : width * 1.3
            return PKStrokePoint(location: CGPoint(x: start.x + CGFloat(step) * 8, y: start.y + bend), timeOffset: TimeInterval(step) / 60,
                                 size: CGSize(width: pointWidth, height: width), opacity: 1, force: 1, azimuth: 0.6, altitude: .pi / 3)
        }
        return PKStroke(ink: PKInk(inkType, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: creationSeconds)))
    }

    private func write(_ strokes: [PKStroke], with tracker: inout PDFPageInkTracker, to document: PDFDocument) throws {
        let cropBox = try XCTUnwrap(document.page(at: 0)).bounds(for: .cropBox)
        let update = tracker.update(for: PKDrawing(strokes: strokes), pageIndex: 0, coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size))
        try PDFPageManager.apply(.updateInk(update), to: document, drawsInkOutlines: true)
    }

    /// The drawing Graphite edits after the document is saved and opened again.
    private func rereadDrawing(_ document: PDFDocument) throws -> PKDrawing {
        let page = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation()))?.page(at: 0))
        return try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: page)))).drawing
    }

    private func assertStarts(of drawing: PKDrawing, are expected: [CGPoint], _ message: String, line: UInt = #line) {
        let starts = drawing.strokes.compactMap { stroke in stroke.path.first?.location.applying(stroke.transform) }
        XCTAssertEqual(starts.count, expected.count, message, line: line)
        for (start, wanted) in zip(starts, expected) {
            XCTAssertEqual(start.x, wanted.x, accuracy: 0.05, message, line: line)
            XCTAssertEqual(start.y, wanted.y, accuracy: 0.05, message, line: line)
        }
    }

    func testInkWrittenOnACroppedPageIsReadWhereItIsAfterAnotherCropAndAfterTheCropIsTakenAway() throws {
        let document = try blankDocument()
        let page = try XCTUnwrap(document.page(at: 0))
        page.setBounds(CGRect(x: 40, y: 30, width: 420, height: 620), for: .cropBox)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let strokes = [stroke(from: CGPoint(x: 60, y: 90), creationSeconds: 100), stroke(from: CGPoint(x: 200, y: 300), creationSeconds: 200)]
        try write(strokes, with: &tracker, to: document)

        // 25 points more cut off at the left, 35 at the top.
        page.setBounds(CGRect(x: 65, y: 40, width: 380, height: 575), for: .cropBox)
        assertStarts(of: try rereadDrawing(document), are: [CGPoint(x: 35, y: 55), CGPoint(x: 175, y: 265)], "Cropped again.")

        page.setBounds(CGRect(origin: .zero, size: Self.pageSize), for: .cropBox)
        assertStarts(of: try rereadDrawing(document), are: [CGPoint(x: 100, y: 140), CGPoint(x: 240, y: 350)], "The whole page shown again.")
    }

    func testInkWrittenOnTheWholePageIsReadWhereItIsWhenThePageItselfWasCutToo() throws {
        let document = try blankDocument()
        let page = try XCTUnwrap(document.page(at: 0))
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        try write([stroke(from: CGPoint(x: 160, y: 190), creationSeconds: 100)], with: &tracker, to: document)
        let cutBox = CGRect(x: 50, y: 20, width: 400, height: 600)
        page.setBounds(cutBox, for: .mediaBox)
        page.setBounds(cutBox, for: .cropBox)
        assertStarts(of: try rereadDrawing(document), are: [CGPoint(x: 110, y: 110)], "Both boxes cut.")
    }

    func testAStrokeAnotherAppMovedIsReadWhereItIsAndTheOthersStay() throws {
        let document = try blankDocument()
        let strokes = [stroke(from: CGPoint(x: 60, y: 90), creationSeconds: 100), stroke(from: CGPoint(x: 200, y: 300), creationSeconds: 200),
                       stroke(from: CGPoint(x: 60, y: 500), creationSeconds: 300)]
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        try write(strokes, with: &tracker, to: document)
        let annotations = try XCTUnwrap(document.page(at: 0)).annotations
        annotations[1].bounds = annotations[1].bounds.offsetBy(dx: 70, dy: -40)

        let drawing = try rereadDrawing(document)
        assertStarts(of: drawing, are: [CGPoint(x: 60, y: 90), CGPoint(x: 270, y: 340), CGPoint(x: 60, y: 500)], "The second went right and down.")
        XCTAssertEqual(PDFStrokeFingerprint(stroke: drawing.strokes[0]), PDFStrokeFingerprint(stroke: strokes[0]))
        XCTAssertEqual(PDFStrokeFingerprint(stroke: drawing.strokes[2]), PDFStrokeFingerprint(stroke: strokes[2]))
    }

    /// A crop of a few points is no less a crop: strokes whose own bounds seemed near enough stayed behind while their
    /// neighbours moved, and after a crop of less than two points the whole page did.
    func testInkIsReadWhereItIsAfterACropOfAFewPoints() throws {
        for inset in [CGFloat(1.2), 1.8, 2.4, 3.2] {
            for wasCroppedBefore in [false, true] {
                let document = try blankDocument()
                let page = try XCTUnwrap(document.page(at: 0))
                if wasCroppedBefore { page.setBounds(page.bounds(for: .mediaBox).insetBy(dx: 30, dy: 30), for: .cropBox) }
                var strokes: [PKStroke] = []
                for (row, inkType) in [PKInk.InkType.pen, .pencil, .marker, .monoline, .fountainPen, .crayon].enumerated() {
                    for column in 0..<4 {
                        strokes.append(stroke(inkType, from: CGPoint(x: 40 + CGFloat(column) * 100, y: 50 + CGFloat(row) * 90), width: 2 + CGFloat(column) * 6,
                                              creationSeconds: TimeInterval(row * 4 + column)))
                    }
                }
                var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
                try write(strokes, with: &tracker, to: document)
                page.setBounds(page.bounds(for: .cropBox).insetBy(dx: inset, dy: inset), for: .cropBox)
                let expected = strokes.compactMap { stroke in stroke.path.first?.location }.map { start in CGPoint(x: start.x - inset, y: start.y - inset) }
                assertStarts(of: try rereadDrawing(document), are: expected, "\(inset) points cut off, cropped before: \(wasCroppedBefore)")
            }
        }
    }

    /// Of a densely written page, the shown document holds the first stroke only: the others' places are read from the file.
    func testAStrokeAnotherAppMovedOnADenselyWrittenPageIsReadWhereItIs() throws {
        let document = try blankDocument()
        let strokes = (0..<80).map { index -> PKStroke in
            let column = CGFloat(index % 4), row = CGFloat(index / 4)
            return stroke(from: CGPoint(x: 20 + column * 110, y: 30 + row * 30), creationSeconds: TimeInterval(index))
        }
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        try write(strokes, with: &tracker, to: document)
        let page = try XCTUnwrap(document.page(at: 0))
        page.annotations[33].bounds = page.annotations[33].bounds.offsetBy(dx: -15, dy: 25)

        let fileData = try XCTUnwrap(document.dataRepresentation())
        let combined = try XCTUnwrap(PDFShownInkCombining.plan(for: fileData)?.groupsByPageIndex[0]?.first)
        XCTAssertEqual(combined.strokes.count, 80)
        let group = PDFCombinedInkGroup(group: combined.group, fileData: fileData, filePageCount: 1, filePageIndex: 0, strokes: combined.strokes)
        let boundsInFile = group.strokeBoundsInFile()
        XCTAssertEqual(boundsInFile.count, 80)
        for annotation in page.annotations {
            let bounds = try XCTUnwrap(annotation.persistentName.flatMap { name in boundsInFile[name] })
            XCTAssertEqual(bounds.midX, annotation.bounds.midX, accuracy: 0.01)
            XCTAssertEqual(bounds.midY, annotation.bounds.midY, accuracy: 0.01)
        }
        let placement = PDFInkPlacement(strokeBounds: [:], combinedInkGroup: group, cropBox: page.bounds(for: .cropBox), mediaBox: page.bounds(for: .mediaBox))
        let placed = placement.placed(PKDrawing(strokes: strokes), strokeNames: combined.strokes.map { stroke in stroke.name ?? "" })
        var expected = strokes.compactMap { stroke in stroke.path.first?.location }
        expected[33] = CGPoint(x: expected[33].x - 15, y: expected[33].y - 25)
        assertStarts(of: placed, are: expected, "Only the stroke that was moved.")
    }

    /// Ink nobody moved keeps its place to the last digit, whatever the ink, its width and what the eraser left of it: the
    /// steps of the undo history find it by its fingerprint.
    func testInkInPlaceIsReadAsItWasDrawn() throws {
        var strokes: [PKStroke] = []
        for (row, inkType) in [PKInk.InkType.pen, .pencil, .marker, .monoline, .fountainPen, .watercolor, .crayon].enumerated() {
            for (column, width) in [CGFloat(2), 8, 24].enumerated() {
                strokes.append(stroke(inkType, from: CGPoint(x: 40 + CGFloat(column) * 150, y: 50 + CGFloat(row) * 90), width: width,
                                      creationSeconds: TimeInterval(row * 3 + column)))
            }
        }
        let cut = strokes[4]
        let keptPart = CGRect(x: cut.renderBounds.minX, y: cut.renderBounds.minY, width: cut.renderBounds.width / 3, height: cut.renderBounds.height)
        #if canImport(UIKit)
        let mask = UIBezierPath(rect: keptPart)
        #else
        let mask = NSBezierPath(rect: keptPart)
        #endif
        strokes[4] = PKStroke(ink: cut.ink, path: cut.path, transform: cut.transform, mask: mask, randomSeed: cut.randomSeed)
        for cropBox in [CGRect(origin: .zero, size: Self.pageSize), CGRect(x: 12, y: 8, width: 470, height: 680)] {
            let document = try blankDocument()
            try XCTUnwrap(document.page(at: 0)).setBounds(cropBox, for: .cropBox)
            var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
            try write(strokes, with: &tracker, to: document)
            let drawing = try rereadDrawing(document)
            assertStarts(of: drawing, are: strokes.compactMap { stroke in stroke.path.first?.location }, "\(cropBox)")
            XCTAssertEqual(drawing.strokes.map(\.transform), strokes.map(\.transform))
        }
    }
}
