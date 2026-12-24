/**
 * File: NotebookImportTapeWriterTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Imported tape written as Graphite's own tape over a page's ink and text, and read back with PDFKit.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import CoreGraphics
import PDFKit
import GraphiteCore
import NotebookImport
import GraphiteTestSupport
@testable import GraphiteApple

final class NotebookImportTapeWriterTests: XCTestCase {
    private struct NoFiles: ImportSourceFiles {
        struct Missing: Error {}
        func contents(of file: ImportedSourceFile) throws -> Data { throw Missing() }
    }

    private static let pageSize = CGSize(width: 400, height: 600)
    private static let black = NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1)
    private static let white = NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)

    func testTapeIsWrittenOverTheInkAndTheTextWhereItWas() throws {
        let samples = [10.0, 100.0].map { x in
            ImportedStrokeSample(location: CGPoint(x: x, y: 110), width: 2, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
        let run = ImportedTextRun(text: "Answer", font: .family("Helvetica Neue"), sizeInPoints: 13, color: Self.black, isUnderlined: false, link: nil)
        let textBox = ImportedTextBox(content: .runs([run]), origin: CGPoint(x: 20, y: 100), width: 100, height: nil, rotationRadiansClockwise: 0, padding: 4,
                                      fillColor: nil)
        let seeThroughRed = NotebookImportColor(red: 1, green: 0, blue: 0, alpha: 0.5)
        let plan = ImportedPagePlan(sourcePageNumber: 1, sizeInPoints: Self.pageSize, background: .plainColor(Self.white),
                                    strokes: [ImportedStroke(ink: .monoline, color: Self.black, samples: samples, outline: nil)],
                                    objectsOverInk: [.textBox(textBox)],
                                    tapes: [ImportedTape(start: CGPoint(x: 10, y: 110), end: CGPoint(x: 130, y: 110), thickness: 24, color: seeThroughRed),
                                            ImportedTape(start: CGPoint(x: 10, y: 200), end: CGPoint(x: 130, y: 260), thickness: 24, color: seeThroughRed)],
                                    report: [])
        let destination = try TemporaryVault.make(prefix: "NotebookImportTape", for: self).location(of: "Imported.pdf")
        _ = try NotebookImportWriter(fileWriter: AtomicFileWriter()).write(
            sourcePageCount: 1, outcomeForPage: { _ in .planned(plan) }, outline: [], sourceFiles: NoFiles(),
            strokeCreationDate: Date(timeIntervalSinceReferenceDate: 0), to: destination)

        let page = try XCTUnwrap(PDFDocument(url: destination)?.page(at: 0))
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Ink", "FreeText", "Square", "Line"], "Tape is over all it hides.")
        let strips = page.annotations.compactMap(PDFShape.init(annotation:))
        XCTAssertEqual(strips.map(\.isTape), [true, true])
        let level = try XCTUnwrap(strips.first).boxRectangle
        XCTAssertEqual(level.minX, 10, accuracy: 0.01)
        XCTAssertEqual(level.minY, 478, accuracy: 0.01, "y counts up from the page's bottom.")
        XCTAssertEqual(level.width, 120, accuracy: 0.01)
        XCTAssertEqual(level.height, 24, accuracy: 0.01)
        XCTAssertEqual(strips.first?.tapeColor, PDFTextColor(red: 1, green: 0, blue: 0), "Opaque: tape hides what is under it.")
        let slanted = try XCTUnwrap(strips.last)
        XCTAssertEqual(slanted.lineWidth, 24, accuracy: 0.01)
        XCTAssertEqual(slanted.start.y, 400, accuracy: 0.01)
        XCTAssertEqual(slanted.end.y, 340, accuracy: 0.01)
    }
}
