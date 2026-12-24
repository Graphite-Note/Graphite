/**
 * File: NotebookImportShapeSessionTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: An imported page's shapes, written by the import and opened, changed and stacked through the PDF session.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
import NotebookImport
@testable import GraphiteUI
import GraphiteTestSupport

/// The way of an imported shape after its page is planned: written as a PDF and opened as a person
/// opens it. The shapes must be the ones the Shapes tool picks up, changes, undoes and saves, at their side of the ink.
@MainActor
final class NotebookImportShapeSessionTests: XCTestCase {
    private struct NoFiles: ImportSourceFiles {
        struct MissingFile: Error {}
        func contents(of file: ImportedSourceFile) throws -> Data { throw MissingFile() }
    }

    private static let white = NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)
    private static let blue = NotebookImportColor(red: 0, green: 0, blue: 1, alpha: 1)

    func testAnImportedShapeIsPickedUpChangedUndoneAndSavedLikeOneDrawnInGraphite() async throws {
        let (session, location) = try await openImportedPage()
        let page = try XCTUnwrap(session.document.page(at: 0))
        // The box's middle line is 60 to 160 from the left and 80 to 140 from the top of a 400-point page.
        let annotation = try XCTUnwrap(session.shapeAnnotation(at: CGPoint(x: 110, y: 290), on: page, tolerance: 2))
        let shape = try XCTUnwrap(PDFShape(annotation: annotation))
        XCTAssertEqual(shape.kind, .rectangle)
        XCTAssertEqual(shape.fillColor, PDFTextColor(red: 0, green: 0, blue: 1))
        XCTAssertEqual(shape.boxRectangle.minX, 58, accuracy: 0.01)
        XCTAssertEqual(shape.boxRectangle.width, 104, accuracy: 0.01)

        var changed = shape
        changed.borderColor = PDFTextColor(red: 1, green: 0, blue: 0)
        changed.end.x += 20
        session.undoManager.beginUndoGrouping()
        try session.changeShape(annotation, on: page, to: changed, actionName: "Change Shape")
        session.undoManager.endUndoGrouping()
        let shapeNow = { try XCTUnwrap(session.shapeAnnotation(named: shape.name, on: page).flatMap(PDFShape.init(annotation:))) }
        XCTAssertEqual(try shapeNow().borderColor, changed.borderColor)
        XCTAssertEqual(try shapeNow().boxRectangle.width, 124, accuracy: 0.01)
        session.undoAvailability.undo()
        XCTAssertEqual(try shapeNow().boxRectangle.width, 104, accuracy: 0.01)
        session.undoAvailability.redo()

        try await session.save()
        let savedPage = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0))
        let savedShape = try XCTUnwrap(savedPage.annotations.first { saved in saved.persistentName == shape.name }.flatMap(PDFShape.init(annotation:)))
        XCTAssertEqual(savedShape.boxRectangle.width, 124, accuracy: 0.01)
    }

    func testAnImportedPageIsStackedAsItWasDrawnAndCanBeRearranged() async throws {
        let (session, _) = try await openImportedPage()
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(page.annotations.map(\.type), ["Line", "Ink", "Square"], "The line was written over, the filled box covers the writing.")
        let line = try XCTUnwrap(page.annotations.first), box = try XCTUnwrap(page.annotations.last)
        XCTAssertEqual(PDFPageManager.stackingPosition(of: line, on: page), 0)
        XCTAssertEqual(PDFPageManager.inkStackingPosition(on: page), 1)
        XCTAssertEqual(PDFPageManager.stackingPosition(of: box, on: page), 2)
        session.undoManager.beginUndoGrouping()
        try session.arrange(box, on: page, .sendToBack)
        session.undoManager.endUndoGrouping()
        XCTAssertEqual(page.annotations.map(\.type), ["Square", "Line", "Ink"])
        session.undoAvailability.undo()
        XCTAssertEqual(page.annotations.map(\.type), ["Line", "Ink", "Square"])
    }

    // MARK: The imported page

    /// A line, writing across it, and a filled box over the end of the writing, on a page of 300 × 400 points.
    private func openImportedPage() async throws -> (PDFSession, URL) {
        let vault = try TemporaryVault.make(prefix: "NotebookImportShapeSession", for: self)
        let location = vault.location(of: "Imported.pdf")
        let outcome = ImportedPageOutcome.planned(try plannedPage())
        _ = try NotebookImportWriter(fileWriter: AtomicFileWriter()).write(sourcePageCount: 1, outcomeForPage: { _ in outcome }, outline: [],
                                                                           sourceFiles: NoFiles(), strokeCreationDate: Date(timeIntervalSinceReferenceDate: 0),
                                                                           to: location)
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        return (session, location)
    }

    private func plannedPage() throws -> ImportedPagePlan {
        let line = ImportedShape(kind: .line, start: CGPoint(x: 20, y: 60), end: CGPoint(x: 20, y: 200), lineColor: Self.blue, lineWidth: 2)
        let box = ImportedShape(kind: .rectangle, start: CGPoint(x: 60, y: 80), end: CGPoint(x: 160, y: 140), lineColor: Self.blue, lineWidth: 4,
                                fillColor: Self.blue)
        let writing = ImportedStroke(ink: .monoline, color: NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1),
                                     samples: stride(from: 10.0, through: 100, by: 2).map { place in
            ImportedStrokeSample(location: CGPoint(x: place, y: 110), width: 2, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }, outline: nil)
        return ImportedPagePlan(sourcePageNumber: 1, sizeInPoints: CGSize(width: 300, height: 400), background: .plainColor(Self.white),
                                strokes: [writing], objectsUnderInk: [.shape(line)], objectsOverInk: [.shape(box)], report: [])
    }
}
