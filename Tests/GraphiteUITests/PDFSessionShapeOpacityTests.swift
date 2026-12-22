/**
 * File: PDFSessionShapeOpacityTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Another application's translucent shape, moved, deleted and put back through the session, stays as
 *              translucent as it was drawn, on the page and in the saved file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
import GraphiteApple
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PDFSessionShapeOpacityTests: XCTestCase {
    private func shapeAnnotation(on page: PDFPage) throws -> PDFAnnotation {
        try XCTUnwrap(page.annotations.first { annotation in PDFShape.isShape(annotation) })
    }

    private func change(_ session: PDFSession, _ operation: () throws -> Void) rethrows {
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        try operation()
    }

    private func assertHalfRed(_ page: PDFPage, at pagePoint: CGPoint, _ message: String, line: UInt = #line) throws {
        let shown = try XCTUnwrap(TranslucentShapePDF.shownColor(at: pagePoint, on: page), line: line)
        XCTAssertEqual(shown[0], 1, accuracy: 0.01, message, line: line)
        XCTAssertEqual(shown[1], 0.5, accuracy: 0.02, message, line: line)
    }

    func testAMovedAndADeletedShapeOfAnotherApplicationComeBackTranslucent() async throws {
        let directory = try TemporaryVault.make(prefix: "PDFSessionShapeOpacity", for: self).root
        let location = directory.appendingPathComponent("Reviewed.pdf")
        try TranslucentShapePDF.data(entries: "/C [1 0 0] /IC [1 0 0] /CA 0.5 /BS << /W 2 >>", appearance: "/Half gs 1 0 0 rg 0 0 120 80 re f").write(to: location)
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        let page = try XCTUnwrap(session.document.page(at: 0))
        let middle = TranslucentShapePDF.middle, movedMiddle = CGPoint(x: middle.x + 100, y: middle.y + 100)

        let annotation = try shapeAnnotation(on: page)
        let shape = try XCTUnwrap(PDFShape(annotation: annotation))
        try change(session) { try session.changeShape(annotation, on: page, to: shape.moved(by: CGVector(dx: 100, dy: 100)), actionName: "Move Shape") }
        try assertHalfRed(page, at: movedMiddle, "Moved.")
        session.undoManager.undo()
        try assertHalfRed(page, at: middle, "Put back where it was.")
        session.undoManager.redo()
        let moved = try shapeAnnotation(on: page)
        try change(session) { try session.changeShape(moved, on: page, to: nil, actionName: "Delete Shape") }
        session.undoManager.undo()
        try assertHalfRed(page, at: movedMiddle, "Deleted and put back.")

        try await session.save()
        let savedPage = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0))
        try assertHalfRed(savedPage, at: movedMiddle, "In the saved file.")
    }
}
