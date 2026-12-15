/**
 * File: PencilDrawingArchiveTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A drawing read back from PencilKit's archive with the indexes of its monoline strokes has those strokes
 *              in monoline ink again, as the strokes that were drawn, though the archive gives them back as pen ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import XCTest
import PencilKit
import GraphiteCore
@testable import GraphiteApple

final class PencilDrawingArchiveTests: XCTestCase {
    private func stroke(_ inkType: PKInk.InkType, atHeight height: CGFloat, creationSeconds: TimeInterval) -> PKStroke {
        let points = (0...12).map { step in
            PKStrokePoint(location: CGPoint(x: 40 + CGFloat(step) * 15, y: height), timeOffset: TimeInterval(step) / 60, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(inkType, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: creationSeconds)))
    }

    /// What PencilKit's archive gives back on iPadOS 27.2: the monoline stroke as pen ink.
    private func archivedAsPen(_ drawnStroke: PKStroke) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: drawnStroke.ink.color), path: drawnStroke.path, transform: drawnStroke.transform, mask: drawnStroke.mask,
                 randomSeed: drawnStroke.randomSeed)
    }

    func testTheMonolineStrokesOfADrawingAreTheOnesKeptBesideItsArchive() {
        let drawing = PKDrawing(strokes: [stroke(.pen, atHeight: 20, creationSeconds: 1), stroke(.monoline, atHeight: 60, creationSeconds: 2),
                                          stroke(.pencil, atHeight: 100, creationSeconds: 3), stroke(.monoline, atHeight: 140, creationSeconds: 4)])
        XCTAssertEqual(PencilDrawingArchive.monolineStrokeIndexes(of: drawing), [1, 3])
        XCTAssertEqual(PencilDrawingArchive.monolineStrokeIndexes(of: PKDrawing()), [])
    }

    func testOnlyTheStrokesAtTheIndexesGetMonolineInkAgainWithEverythingElseOfTheirs() {
        let drawnMonoline = stroke(.monoline, atHeight: 60, creationSeconds: 100)
        let pen = stroke(.pen, atHeight: 140, creationSeconds: 200)
        let archived = PKDrawing(strokes: [pen, archivedAsPen(drawnMonoline)])
        let restored = PencilDrawingArchive.drawing(archived, withMonolineInkAt: [1])
        XCTAssertEqual(restored.strokes.map(\.ink.inkType), [.pen, .monoline])
        XCTAssertEqual(restored.strokes.map(PDFStrokeFingerprint.init(stroke:)), [pen, drawnMonoline].map(PDFStrokeFingerprint.init(stroke:)),
                       "Path, transform, mask and random seed are the drawn stroke's.")
        XCTAssertEqual(restored.strokes[1].randomSeed, drawnMonoline.randomSeed)
        XCTAssertEqual(PencilDrawingArchive.drawing(archived, withMonolineInkAt: [1, 2]).strokes.map(\.ink.inkType), [.pen, .pen],
                       "Indexes past the last stroke were not kept with this archive and change nothing.")
        XCTAssertEqual(PencilDrawingArchive.drawing(archived, withMonolineInkAt: []).strokes.map(\.ink.inkType), [.pen, .pen])
    }

    func testADrawingReadBackFromItsArchiveAndItsMonolineStrokesIsTheDrawingThatWasArchived() throws {
        let drawing = PKDrawing(strokes: [stroke(.monoline, atHeight: 60, creationSeconds: 100), stroke(.pen, atHeight: 140, creationSeconds: 200),
                                          stroke(.monoline, atHeight: 180, creationSeconds: 300)])
        let reread = try PencilDrawingArchive.drawing(fromStrokeData: drawing.dataRepresentation(),
                                                      monolineStrokeIndexes: PencilDrawingArchive.monolineStrokeIndexes(of: drawing))
        XCTAssertEqual(reread.strokes.map(\.ink.inkType), [.monoline, .pen, .monoline])
        XCTAssertEqual(reread.strokes.map(PDFStrokeFingerprint.init(stroke:)), drawing.strokes.map(PDFStrokeFingerprint.init(stroke:)))
    }
}
