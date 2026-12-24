/**
 * File: PDFSessionTapeTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Uncovering tape through the PDF's session is no change of the PDF: nothing to save, nothing to undo, and it lasts while
 *              the strip is moved or put back; laying, moving and deleting tape are steps of the history; and the kept choices.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFSessionTapeTests: XCTestCase {
    private var directory: URL!
    private let strip = PDFShape.tape(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 200, y: 300), color: PDFShape.defaultTapeColor)
    private let otherStrip = PDFShape.tape(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 200, y: 200), color: PDFShape.defaultTapeColor)

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "PDFSessionTape", for: self).root
    }

    private func openSession() async throws -> (session: PDFSession, page: PDFPage, location: URL) {
        let location = directory.appendingPathComponent("Flashcards.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        return (session, try XCTUnwrap(session.document.page(at: 0)), location)
    }

    private func step(in session: PDFSession, _ operation: () throws -> Void) rethrows {
        session.undoManager.beginUndoGrouping()
        defer { session.undoManager.endUndoGrouping() }
        try operation()
    }

    func testUncoveringLeavesNothingToSaveAndNothingToUndo() async throws {
        let (session, page, location) = try await openSession()
        try step(in: session) { try session.addShape(strip, on: page) }
        XCTAssertEqual(session.undoManager.undoActionName, "Add Tape")
        try await session.save()
        XCTAssertFalse(session.hasUnsavedChanges)
        let savedFile = try Data(contentsOf: location)
        let version = session.changeVersion, coveringVersion = session.tapeCoveringVersion
        let tape = try XCTUnwrap(session.tapeAnnotations(on: page).first)
        XCTAssertFalse(tape.isUncoveredTape, "A new strip covers.")
        var redrawCount = 0
        session.registerPageObjectsChangeObserver(for: self) { redrawCount += 1 }
        defer { session.unregisterPageObjectsChangeObserver(for: self) }

        session.toggleTape(tape, on: page)
        XCTAssertTrue(tape.isUncoveredTape)
        XCTAssertEqual(redrawCount, 1, "The views draw it again.")
        XCTAssertGreaterThan(session.tapeCoveringVersion, coveringVersion)
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(session.changeVersion, version)
        XCTAssertEqual(session.undoManager.undoActionName, "Add Tape", "Undo still takes the strip away.")
        XCTAssertTrue(PDFShape(annotation: tape)?.isTape == true)

        try await session.save()
        XCTAssertEqual(try Data(contentsOf: location), savedFile)
        session.toggleTape(tape, on: page)
        XCTAssertFalse(tape.isUncoveredTape)
    }

    func testAStripUncoveredWhileThePDFIsSavedIsWrittenCovering() async throws {
        let (session, page, location) = try await openSession()
        try step(in: session) { try session.addShape(strip, on: page) }
        session.toggleTape(try XCTUnwrap(session.tapeAnnotations(on: page).first), on: page)
        try await session.save()
        let reopened = try await PDFSession.open(location)
        let reopenedPage = try XCTUnwrap(reopened.document.page(at: 0))
        let tape = try XCTUnwrap(reopened.tapeAnnotations(on: reopenedPage).first)
        XCTAssertFalse(tape.isUncoveredTape)
        XCTAssertEqual(PDFShape(annotation: tape)?.tapeColor.hex, PDFShape.defaultTapeColor.hex)
        XCTAssertEqual(PDFShape(annotation: tape)?.boxRectangle, strip.boxRectangle)
    }

    func testAnUncoveredStripStaysUncoveredWhileItIsMovedAndUndone() async throws {
        let (session, page, _) = try await openSession()
        try step(in: session) { try session.addShape(strip, on: page) }
        let tape = try XCTUnwrap(session.tapeAnnotations(on: page).first)
        session.toggleTape(tape, on: page)
        let moved = strip.moved(by: CGVector(dx: 30, dy: 40))
        try step(in: session) { try session.changeShape(tape, on: page, to: moved, actionName: "Move Tape") }
        XCTAssertEqual(session.tapeAnnotations(on: page).map(\.isUncoveredTape), [true])
        XCTAssertNotNil(session.tapeAnnotation(at: CGPoint(x: 220, y: 340), on: page))
        session.undoManager.undo()
        XCTAssertEqual(session.tapeAnnotations(on: page).map(\.isUncoveredTape), [true])
        XCTAssertNil(session.tapeAnnotation(at: CGPoint(x: 220, y: 340), on: page))
        session.undoManager.undo()
        XCTAssertEqual(session.tapeAnnotations(on: page), [])
        session.undoManager.redo()
        XCTAssertEqual(session.tapeAnnotations(on: page).count, 1)
    }

    func testAllTapeOfAPageIsUncoveredAndCoveredTogether() async throws {
        let (session, page, _) = try await openSession()
        let shape = PDFShape(kind: .rectangle, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 80, y: 80), borderColor: .black, fillColor: .black, lineWidth: 1)
        try step(in: session) { for added in [strip, shape, otherStrip] { try session.addShape(added, on: page) } }
        let strips = session.tapeAnnotations(on: page)
        XCTAssertEqual(strips.compactMap(\.persistentName), [strip.name, otherStrip.name], "Shapes are no tape.")
        session.toggleTape(strips[0], on: page)
        session.setTapeUncovered(true, strips, on: page)
        XCTAssertEqual(strips.map(\.isUncoveredTape), [true, true])
        let version = session.tapeCoveringVersion
        session.setTapeUncovered(true, strips, on: page)
        XCTAssertEqual(session.tapeCoveringVersion, version, "Nothing changed, so nothing is drawn again.")
        session.setTapeUncovered(false, strips, on: page)
        XCTAssertEqual(strips.map(\.isUncoveredTape), [false, false])
    }

    /// A thumbnail is kept until the page is edited, and uncovering is no edit.
    func testAThumbnailDrawnWhileAStripIsUncoveredShowsItCovering() async throws {
        let (session, page, _) = try await openSession()
        try step(in: session) { try session.addShape(strip.recoloringTape(PDFTextColor(red: 0, green: 0, blue: 1)), on: page) }
        session.toggleTape(try XCTUnwrap(session.tapeAnnotations(on: page).first), on: page)
        let thumbnail = await PDFThumbnailRenderer().thumbnail(for: page, version: 0, fitting: CGSize(width: 400, height: 600), scale: 1)
        #if os(macOS)
        let image = try XCTUnwrap(thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #else
        let image = try XCTUnwrap(thumbnail?.cgImage)
        #endif
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // The pixel at (150, 300) of the page, the middle of the strip.
            context.draw(image, in: CGRect(x: -150, y: -300, width: 400, height: 600))
        }
        XCTAssertGreaterThan(pixel[2], 200)
        XCTAssertLessThan(pixel[0], 60, "The strip's own colour, not the wash of an uncovered one.")
    }

    // MARK: What is kept on the device

    func testTheShapesRowKeepsTapeAndItsColourAndReadsWhatWasKeptBefore() throws {
        let tape = PDFMarkupShapeStyle(kind: .oval, borderColor: .black, fillColor: nil, width: .bold, isTape: true, tapeColor: PDFTextColor(red: 0, green: 0, blue: 1))
        XCTAssertEqual(PDFMarkupShapeStyle(rawValue: tape.rawValue), tape)
        var shapeAgain = tape
        shapeAgain.isTape = false
        XCTAssertEqual(PDFMarkupShapeStyle(rawValue: shapeAgain.rawValue), shapeAgain, "The tape's colour is kept while a shape is drawn.")
        let former = try XCTUnwrap(PDFMarkupShapeStyle(rawValue: "rectangle medium #000000 none"))
        XCTAssertFalse(former.isTape)
        XCTAssertEqual(former.rawValue, "rectangle medium #000000 none", "Without tape the kept words are as before.")
        XCTAssertNil(PDFMarkupShapeStyle(rawValue: "rectangle medium #000000 none #0000ff glue"))
    }

    func testTheNextStripsColourIsKept() throws {
        let preferences = try IsolatedDeviceState.make(prefix: "PDFSessionTape", for: self).preferences
        XCTAssertEqual(PDFTapeColorChoice.stored(in: preferences), PDFShape.defaultTapeColor)
        let white = PDFTextColor(red: 1, green: 1, blue: 1)
        PDFTapeColorChoice.store(white, in: preferences)
        XCTAssertEqual(PDFTapeColorChoice.stored(in: preferences), white)
        let names = PDFTapeColorChoice.choices(storedPalette: nil).map(\.name)
        XCTAssertEqual(Array(names.prefix(2)), ["Masking Tape", "White"])
        XCTAssertEqual(Set(names).count, names.count, "No colour is offered twice.")
    }
}
