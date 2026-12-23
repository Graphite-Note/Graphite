/**
 * File: PDFInkHistoryTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Pencil ink in a PDF's own undo history: it survives page canvases being released and the
 *              view being rebuilt, and never mixes two PDFs.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 23/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

/// Pencil ink in a PDF's own undo history: it survives page canvases being released and
/// the view being rebuilt, and never mixes two PDFs.
@MainActor
final class PDFInkHistoryTests: XCTestCase {
    private var windows: [UIWindow] = []
    private var locations: [URL] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in locations { try? FileManager.default.removeItem(at: location) }
        locations = []
    }

    func testInkUndoAndRedoWorkAfterThePageCanvasWasReleased() async throws {
        let session = try await openNotebook(pageCount: 20)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: firstPage, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        try await waitUntil { session.undoAvailability.canUndo }

        // Scrolling far enough releases the first page's canvas.
        for pageIndex in 1..<session.pageCount {
            session.go(to: pageIndex)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 60)
        }
        let coordinator = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        try await waitUntil { coordinator.editingCanvas(for: firstPage) == nil }

        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(inkCount(on: firstPage), 0, "Undo reaches a page whose canvas is gone.")
        XCTAssertEqual(session.currentPageIndex, 0, "Undo shows the page it changed.")
        XCTAssertTrue(session.undoAvailability.canRedo)

        session.undoAvailability.redo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(inkCount(on: firstPage), 1)
        // A canvas made for the page again restores the redone stroke from the page.
        let restoredCanvas = try await editingCanvas(for: firstPage, in: session)
        XCTAssertEqual(restoredCanvas.drawing.strokes.count, 1)
        attachScreenshot(of: controller, named: "Ink redone on a page whose canvas was released")

        try await session.save()
        let saved = try XCTUnwrap(PDFDocument(url: session.location))
        XCTAssertEqual(saved.page(at: 0)?.annotations.filter { annotation in annotation.type == "Ink" }.count, 1)
    }

    /// The lasso's drag shows the drawing without the strokes it drags, which no step knows:
    /// Undo said the ink changed in a way the step does not know, and the step was lost.
    func testUndoDuringADragOfTheLassosSelectionPutsItsStrokesBackAndUndoes() async throws {
        let session = try await openNotebook(pageCount: 1)
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: page, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil { self.inkCount(on: page) == 1 }
        endEvent(of: session)
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [stroke(atHeight: 200)])
        try await waitUntil { self.inkCount(on: page) == 2 }
        endEvent(of: session)

        canvas.selectsInk = true
        canvas.inkSelection.select([0])
        canvas.inkSelection.selectionDragDidBegin()
        XCTAssertEqual(canvas.drawing.strokes.count, 1, "The drag shows the drawing without its stroke.")
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(canvas.drawing.strokes.count, 1, "The stroke dragged is back and the last stroke is undone.")
        XCTAssertEqual(try XCTUnwrap(canvas.drawing.strokes.first?.path.first).location.y, 100, accuracy: 0.01)
        XCTAssertEqual(inkCount(on: page), 1)
        endEvent(of: session)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(canvas.drawing.strokes.count, 0, "The history goes on working.")
    }

    /// A selection given up during its drag leaves the drawing as the history knows it.
    func testClearingASelectionDuringItsDragPutsItsStrokesBack() async throws {
        let session = try await openNotebook(pageCount: 1)
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: page, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil { self.inkCount(on: page) == 1 }
        canvas.selectsInk = true
        canvas.inkSelection.select([0])
        canvas.inkSelection.selectionDragDidBegin()
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
        canvas.inkSelection.clearSelection()
        XCTAssertEqual(canvas.drawing.strokes.count, 1)
    }

    /// The page shows without the ink dragged: a save meanwhile, as the autosave's, recorded it as erased and wrote the
    /// file without it, and the drag's end as new ink, which took two steps to undo.
    func testASaveDuringADragOfTheLassosSelectionKeepsTheInkDragged() async throws {
        let session = try await openNotebook(pageCount: 1)
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: page, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100), stroke(atHeight: 200)])
        try await waitUntil { self.inkCount(on: page) == 2 }
        endEvent(of: session)
        canvas.selectsInk = true
        canvas.inkSelection.select([0])
        canvas.inkSelection.selectionDragDidBegin()
        XCTAssertEqual(canvas.drawing.strokes.count, 1, "The drag shows the drawing without its stroke.")

        try await session.save()
        XCTAssertEqual(inkCount(on: page), 2)
        let saved = try await PDFSession.open(session.location)
        XCTAssertEqual(try PDFSession.editableInk(on: XCTUnwrap(saved.document.page(at: 0))).drawing.strokes.count, 2)
        XCTAssertTrue(canvas.isDraggingInkSelection, "The save leaves the drag alone.")
        XCTAssertEqual(canvas.drawing.strokes.count, 1)

        canvas.inkSelection.clearSelection()
        XCTAssertEqual(canvas.drawing.strokes.count, 2)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(inkCount(on: page), 0, "The strokes drawn are the only step.")
    }

    /// A page's view taken away in the middle of a drag, as by closing the PDF.
    func testAPageLetGoDuringADragOfTheLassosSelectionKeepsTheInkDragged() async throws {
        let session = try await openNotebook(pageCount: 1)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: page, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100), stroke(atHeight: 200)])
        try await waitUntil { self.inkCount(on: page) == 2 }
        canvas.selectsInk = true
        canvas.inkSelection.select([0])
        canvas.inkSelection.selectionDragDidBegin()
        let coordinator = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        coordinator.detach()
        XCTAssertEqual(inkCount(on: page), 2)
        XCTAssertEqual(try PDFSession.editableInk(on: page).drawing.strokes.count, 2)
        _ = controller
    }

    /// Zoomed in, a page is several screens tall: Undo shows the ink it changed, not the page's top.
    func testUndoOnAnotherPageShowsTheInkItChanged() async throws {
        let session = try await openNotebook(pageCount: 8)
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 3))
        session.go(to: 3)
        let canvas = try await editingCanvas(for: page, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 780)])
        try await waitUntil { self.inkCount(on: page) == 1 }
        endEvent(of: session)
        let pdfView = try XCTUnwrap(session.pdfView)
        pdfView.autoScales = false
        pdfView.scaleFactor = 3
        session.go(to: 7)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)

        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
        let shownOfPage = pdfView.convert(pdfView.bounds, to: page)
        let cropBox = page.bounds(for: .cropBox)
        let inkOnPage = CGRect(x: cropBox.minX + 50, y: cropBox.maxY - 784, width: 100, height: 8)
        XCTAssertTrue(shownOfPage.intersects(inkOnPage), "\(shownOfPage) shows the ink at \(inkOnPage)")
    }

    func testInkUndoSurvivesRebuildingThePDFView() async throws {
        let session = try await openNotebook(pageCount: 2)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: firstPage, in: session)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        endEvent(of: session)
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [stroke(atHeight: 200)])
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        endEvent(of: session)

        // Another tab replaces the PDF on screen, then the PDF's tab comes back.
        controller.rootView = AnyView(Text("Another tab"))
        try await waitUntil { self.descendants(of: controller.view, matching: PDFPageCanvasView.self).isEmpty }
        controller.rootView = AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let newCanvas = try await editingCanvas(for: firstPage, in: session)
        XCTAssertFalse(newCanvas === canvas)
        XCTAssertEqual(newCanvas.drawing.strokes.count, 2)

        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        XCTAssertEqual(newCanvas.drawing.strokes.count, 1, "The rebuilt view's canvas shows the undone drawing.")
        session.undoAvailability.undo()
        try await waitUntil { self.inkCount(on: firstPage) == 0 }
        XCTAssertEqual(newCanvas.drawing.strokes.count, 0)
        session.undoAvailability.redo()
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        XCTAssertEqual(newCanvas.drawing.strokes.count, 1)
    }

    /// Strokes drawn in a color from a hex value, and strokes the lasso moved, read back a
    /// little different from the page's stored drawing. Undo found them changed and refused
    /// ("The ink on this page changed in a way this step does not know") once the view was
    /// rebuilt, as on a tab switch, or the page's canvas was released far from it.
    func testColoredAndMovedStrokesAreUndoneAfterThePageInkIsReadBackFromTheFile() async throws {
        let session = try await openNotebook(pageCount: 20)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: firstPage, in: session)
        canvas.drawing = PKDrawing(strokes: [coloredStroke(atHeight: 100.37)])
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        endEvent(of: session)
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [movedStroke(atHeight: 200.61)])
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        endEvent(of: session)

        // Another tab replaces the PDF on screen; the canvas made when it comes back reads
        // the page's ink from its stored drawing.
        controller.rootView = AnyView(Text("Another tab"))
        try await waitUntil { self.descendants(of: controller.view, matching: PDFPageCanvasView.self).isEmpty }
        controller.rootView = AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let newCanvas = try await editingCanvas(for: firstPage, in: session)
        XCTAssertEqual(newCanvas.drawing.strokes.count, 2)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "A moved stroke is undone after the view was rebuilt.")
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        session.undoAvailability.redo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil { self.inkCount(on: firstPage) == 2 }

        // Scrolling far enough releases the canvas, and undo changes the page's ink itself.
        for pageIndex in 1..<session.pageCount {
            session.go(to: pageIndex)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 60)
        }
        let coordinator = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        try await waitUntil { coordinator.editingCanvas(for: firstPage) == nil }
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "A moved stroke is undone after its page's canvas was released.")
        XCTAssertEqual(inkCount(on: firstPage), 1)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "A colored stroke is undone after its page's canvas was released.")
        XCTAssertEqual(inkCount(on: firstPage), 0)
    }

    /// The pixel eraser cuts strokes with masks, which PencilKit stores to a hundredth of a point.
    /// On the physical iPad (2026-12-03), erasing on a PDF page and then switching tabs made Undo say
    /// "The ink on this page changed in a way this step does not know": the canvas made when the
    /// PDF came back read the cut strokes from the page's stored drawing, with masks a hundredth
    /// of a point off the ones the step recorded.
    func testPixelErasingIsUndoneAfterThePageInkIsReadBackFromTheFile() async throws {
        let session = try await openNotebook(pageCount: 20)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: firstPage, in: session)
        canvas.drawing = PKDrawing(strokes: [coloredStroke(atHeight: 100.37), coloredStroke(atHeight: 140.61)])
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        endEvent(of: session)
        // What Graphite's pixel eraser gives the canvas when the Pencil lifts (`PixelEraserController`).
        canvas.setDrawingMadeByCanvas(PixelEraserPass.erasing(canvas.drawing, along: sweep(atX: 80.37), width: 3.3))
        try await waitUntil { self.inkCount(on: firstPage) == 4 }
        endEvent(of: session)
        canvas.setDrawingMadeByCanvas(PixelEraserPass.erasing(canvas.drawing, along: sweep(atX: 120.91), width: 3.3))
        try await waitUntil { self.inkCount(on: firstPage) == 6 }
        endEvent(of: session)
        XCTAssertTrue(canvas.drawing.strokes.allSatisfy { stroke in stroke.mask != nil })

        // Another tab replaces the PDF on screen, and the canvas made when it comes back reads the cut strokes from the page.
        controller.rootView = AnyView(Text("Another tab"))
        try await waitUntil { self.descendants(of: controller.view, matching: PDFPageCanvasView.self).isEmpty }
        controller.rootView = AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let newCanvas = try await editingCanvas(for: firstPage, in: session)
        XCTAssertEqual(newCanvas.drawing.strokes.count, 6)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The second cut is undone after the view was rebuilt.")
        try await waitUntil { self.inkCount(on: firstPage) == 4 }
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The first cut is undone after the second one was.")
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        XCTAssertTrue(newCanvas.drawing.strokes.allSatisfy { stroke in stroke.mask == nil }, "The strokes are whole again.")
        session.undoAvailability.redo()
        session.undoAvailability.redo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil { self.inkCount(on: firstPage) == 6 }

        // Scrolling far enough releases the canvas, and undo changes the page's stored ink itself.
        for pageIndex in 1..<session.pageCount {
            session.go(to: pageIndex)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 60)
        }
        let coordinator = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        try await waitUntil { coordinator.editingCanvas(for: firstPage) == nil }
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "A cut is undone after its page's canvas was released.")
        XCTAssertEqual(inkCount(on: firstPage), 4)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(inkCount(on: firstPage), 2)
    }

    /// Reported 2026-12-16 from a page of monoline handwriting on the iPad: Undo said "The ink on this page changed in a
    /// way this step does not know". Six of the page's 690 strokes were pieces the pixel eraser left that show no ink, so
    /// they had no annotation, and a page keeps which strokes are monoline in their annotations: PencilKit's stored drawing
    /// gives monoline ink back as pen. Read back from the page, as after a tab switch, those pieces were pen strokes the
    /// step had not recorded.
    func testAnEraseLeavingAPieceThatShowsNoInkIsUndoneAfterThePageInkIsReadBack() async throws {
        let session = try await openNotebook(pageCount: 20)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: firstPage, in: session)
        canvas.drawing = PKDrawing(strokes: [monolineStroke(atHeight: 100), monolineStroke(atHeight: 140)])
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        endEvent(of: session)
        // What an eraser can leave of the second stroke, as on the reported page: a piece masked to a tenth of a point
        // beside its ink, which shows nothing and so has no annotation.
        let secondStroke = canvas.drawing.strokes[1]
        let pieceShowingNoInk = PKStroke(ink: secondStroke.ink, path: secondStroke.path, transform: secondStroke.transform,
                                         mask: UIBezierPath(rect: CGRect(x: 110.76, y: 129.87, width: 0.1, height: 0.1)), randomSeed: secondStroke.randomSeed)
        canvas.setDrawingMadeByCanvas(PKDrawing(strokes: [canvas.drawing.strokes[0], pieceShowingNoInk]))
        try await waitUntil { self.inkCount(on: firstPage) == 1 }
        endEvent(of: session)
        XCTAssertEqual(canvas.drawing.strokes.count, 2, "The piece stays in the drawing.")

        // Another tab replaces the PDF on screen, and the canvas made when it comes back reads the strokes from the page.
        controller.rootView = AnyView(Text("Another tab"))
        try await waitUntil { self.descendants(of: controller.view, matching: PDFPageCanvasView.self).isEmpty }
        controller.rootView = AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let newCanvas = try await editingCanvas(for: firstPage, in: session)
        XCTAssertEqual(newCanvas.drawing.strokes.count, 2)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The erase is undone after the page's ink was read back.")
        try await waitUntil { self.inkCount(on: firstPage) == 2 }
        XCTAssertEqual(newCanvas.drawing.strokes.map(\.ink.inkType), [.monoline, .monoline], "The whole stroke is back, in its own ink.")
        XCTAssertNil(newCanvas.drawing.strokes[1].mask)
        session.undoAvailability.redo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil { self.inkCount(on: firstPage) == 1 }

        // Scrolling far enough releases the canvas, and undo changes the page's stored ink itself.
        for pageIndex in 1..<session.pageCount {
            session.go(to: pageIndex)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 60)
        }
        let coordinator = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        try await waitUntil { coordinator.editingCanvas(for: firstPage) == nil }
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The erase is undone after its page's canvas was released.")
        XCTAssertEqual(inkCount(on: firstPage), 2)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The strokes are undone too.")
        XCTAssertEqual(inkCount(on: firstPage), 0)
    }

    func testTwoPDFsKeepSeparateHistories() async throws {
        let lectureSession = try await openNotebook(pageCount: 1)
        let slidesSession = try await openNotebook(pageCount: 1)
        _ = try host(AnyView(HStack(spacing: 0) {
            NavigationStack { PDFPane(session: lectureSession, resolveConflict: { _ in }) }
            NavigationStack { PDFPane(session: slidesSession, resolveConflict: { _ in }) }
        }))
        let lecturePage = try XCTUnwrap(lectureSession.document.page(at: 0))
        let slidesPage = try XCTUnwrap(slidesSession.document.page(at: 0))
        let lectureCanvas = try await editingCanvas(for: lecturePage, in: lectureSession)
        let slidesCanvas = try await editingCanvas(for: slidesPage, in: slidesSession)
        lectureCanvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil { self.inkCount(on: lecturePage) == 1 }
        slidesCanvas.drawing = PKDrawing(strokes: [stroke(atHeight: 150)])
        try await waitUntil { self.inkCount(on: slidesPage) == 1 }

        let lectureView = try XCTUnwrap(lectureSession.pdfView as? GraphitePDFDisplayView)
        let slidesView = try XCTUnwrap(slidesSession.pdfView as? GraphitePDFDisplayView)
        XCTAssertTrue(lectureView.undoManager === lectureSession.undoManager, "⌘Z in a PDF reaches its own history.")
        XCTAssertTrue(slidesView.undoManager === slidesSession.undoManager)
        XCTAssertFalse(lectureCanvas.undoManager === lectureView.window?.undoManager, "PencilKit's own steps stay out of the window's history.")

        // The latest stroke in the window is the slides', yet undo in the lecture undoes the lecture's.
        lectureView.undoManager?.undo()
        XCTAssertEqual(inkCount(on: lecturePage), 0)
        XCTAssertEqual(inkCount(on: slidesPage), 1)
        XCTAssertFalse(lectureSession.undoAvailability.canUndo)
        XCTAssertTrue(slidesSession.undoAvailability.canUndo)
    }

    // MARK: Drawing changes

    func testAddedStrokeIsStoredAloneAndUndoneExactly() throws {
        let first = stroke(atHeight: 100)
        let second = stroke(atHeight: 200)
        let before = PKDrawing(strokes: [first])
        let after = PKDrawing(strokes: [first, second])
        let change = try XCTUnwrap(PencilDrawingChange(from: before, to: after))
        XCTAssertEqual(change.changedStrokeCount, 1, "Only the new stroke is kept.")
        XCTAssertEqual(change.reverting(after)?.strokes.map(\.path.creationDate), before.strokes.map(\.path.creationDate))
        XCTAssertEqual(change.reapplying(to: before)?.strokes.map(\.path.creationDate), after.strokes.map(\.path.creationDate))
        XCTAssertNil(PencilDrawingChange(from: after, to: after), "No change, no step.")
    }

    func testAStrokeAddedAfterTheOthersIsRecognizedFromTheStrokeBeforeIt() throws {
        let strokes = (1...3).map { number in stroke(atHeight: CGFloat(number) * 100) }
        let before = PKDrawing(strokes: Array(strokes.prefix(2)))
        let after = PKDrawing(strokes: strokes)
        let change = try XCTUnwrap(PencilDrawingChange(appendingLastStrokeOf: after, to: before))
        XCTAssertEqual(change.appendedStrokeIndex, 2)
        XCTAssertEqual(change.changedStrokeCount, PencilDrawingChange(from: before, to: after)?.changedStrokeCount)
        XCTAssertEqual(change.reverting(after)?.strokes.map(\.path.creationDate), before.strokes.map(\.path.creationDate))
        XCTAssertEqual(change.reapplying(to: before)?.strokes.map(\.path.creationDate), after.strokes.map(\.path.creationDate))
        XCTAssertNotNil(PencilDrawingChange(appendingLastStrokeOf: PKDrawing(strokes: [strokes[0]]), to: PKDrawing()))

        let replacedBeforeTheLast = PKDrawing(strokes: [strokes[0], stroke(atHeight: 500), strokes[2]])
        XCTAssertNil(PencilDrawingChange(appendingLastStrokeOf: replacedBeforeTheLast, to: before))
        XCTAssertNil(PencilDrawingChange(appendingLastStrokeOf: before, to: before), "No stroke more, no added stroke.")
        XCTAssertNil(PencilDrawingChange(appendingLastStrokeOf: after, to: PKDrawing(strokes: [strokes[0]])))
    }

    /// FR-104: a stroke drawn with an inking tool converts and hides only that stroke. An
    /// annotation of the page shown on purpose stays shown, which a pass over every
    /// annotation of the page would have hidden.
    func testAPencilStrokeTouchesOnlyItsOwnAnnotationAndAnEraseStillFindsTheRightOne() async throws {
        let session = try await openNotebook(pageCount: 1)
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        let canvas = try await editingCanvas(for: page, in: session)
        let strokes = (1...4).map { number in stroke(atHeight: CGFloat(number) * 100) }
        canvas.drawing = PKDrawing(strokes: Array(strokes.prefix(3)))
        try await waitUntil { self.inkCount(on: page) == 3 }
        endEvent(of: session)
        let firstAnnotation = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" })
        XCTAssertFalse(firstAnnotation.shouldDisplay, "The canvas shows the page's ink.")
        firstAnnotation.shouldDisplay = true

        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvas.toolUseDidBegin()
        canvas.drawing = PKDrawing(strokes: strokes)
        try await waitUntil { self.inkCount(on: page) == 4 }
        endEvent(of: session)
        let addedAnnotation = try XCTUnwrap(page.annotations.last { annotation in annotation.type == "Ink" })
        XCTAssertFalse(addedAnnotation.shouldDisplay, "The new stroke's annotation is hidden under the canvas.")
        XCTAssertTrue(firstAnnotation.shouldDisplay, "No other annotation of the page was looked at.")
        firstAnnotation.shouldDisplay = false

        session.undoAvailability.undo()
        try await waitUntil { self.inkCount(on: page) == 3 }
        session.undoAvailability.redo()
        try await waitUntil { self.inkCount(on: page) == 4 }

        canvas.tool = PKEraserTool(.vector)
        canvas.toolUseDidBegin()
        let erased = PKDrawing(strokes: [strokes[0], strokes[2], strokes[3]])
        canvas.drawing = erased
        try await waitUntil { self.inkCount(on: page) == 3 }
        endEvent(of: session)
        try await session.save()
        let savedPage = try XCTUnwrap(PDFDocument(url: session.location)?.page(at: 0))
        let restored = try XCTUnwrap(PDFPageInkTracker.restoring(XCTUnwrap(PDFInkGroups.editableGroup(on: savedPage))))
        XCTAssertEqual(restored.drawing.strokes.map(\.path.creationDate), erased.strokes.map(\.path.creationDate))
        XCTAssertEqual(inkCount(on: savedPage), 3)
    }

    func testErasingAStrokeInTheMiddleKeepsItsPlace() throws {
        let strokes = (1...4).map { number in stroke(atHeight: CGFloat(number) * 100) }
        let before = PKDrawing(strokes: strokes)
        let after = PKDrawing(strokes: [strokes[0], strokes[1], strokes[3]])
        let change = try XCTUnwrap(PencilDrawingChange(from: before, to: after))
        XCTAssertEqual(change.changedStrokeCount, 1)
        XCTAssertEqual(change.reverting(after)?.strokes.map(\.path.creationDate), strokes.map(\.path.creationDate))
    }

    func testReorderedStrokesFallBackToTheChangedRun() throws {
        let strokes = (1...4).map { number in stroke(atHeight: CGFloat(number) * 100) }
        let before = PKDrawing(strokes: strokes)
        let after = PKDrawing(strokes: [strokes[0], strokes[2], strokes[1], strokes[3]])
        let change = try XCTUnwrap(PencilDrawingChange(from: before, to: after))
        XCTAssertEqual(change.reverting(after)?.strokes.map(\.path.creationDate), strokes.map(\.path.creationDate))
        XCTAssertEqual(change.reapplying(to: before)?.strokes.map(\.path.creationDate), after.strokes.map(\.path.creationDate))
    }

    func testChangeRefusesADrawingItDidNotProduce() throws {
        let first = stroke(atHeight: 100)
        let change = try XCTUnwrap(PencilDrawingChange(from: PKDrawing(), to: PKDrawing(strokes: [first])))
        XCTAssertNil(change.reverting(PKDrawing(strokes: [stroke(atHeight: 300)])), "Another stroke in its place is not undone blindly.")
        XCTAssertNil(change.reverting(PKDrawing()))
    }

    func testColoredAndMovedStrokesKeepTheirPlaceInTheHistoryThroughTheStoredDrawing() throws {
        let drawn = PKDrawing(strokes: [coloredStroke(atHeight: 100.37), movedStroke(atHeight: 200.61)])
        let readBack = try PKDrawing(data: drawn.dataRepresentation())
        XCTAssertNotEqual(readBack.strokes[1].transform, drawn.strokes[1].transform, "PencilKit stores the transform less precisely.")
        let change = try XCTUnwrap(PencilDrawingChange(from: PKDrawing(), to: drawn))
        XCTAssertEqual(change.reverting(readBack)?.strokes.count, 0, "Undo finds the strokes it recorded in the stored drawing.")
        XCTAssertNil(PencilDrawingChange(from: drawn, to: readBack), "Reading the drawing back is no change.")
        let recolored = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .systemRed), path: drawn.strokes[0].path), drawn.strokes[1]])
        XCTAssertEqual(PencilDrawingChange(from: drawn, to: recolored)?.changedStrokeCount, 2, "A recolored stroke is still a change.")
    }

    /// A cut stroke, stored and read back, is still the stroke a step recorded, and so is one built again by Undo
    /// and stored again. Two pieces of one stroke stay apart.
    func testCutStrokesKeepTheirPlaceInTheHistoryThroughTheStoredDrawing() throws {
        let whole = PKDrawing(strokes: [coloredStroke(atHeight: 100.37), coloredStroke(atHeight: 140.61)])
        let cutOnce = PixelEraserPass.erasing(whole, along: sweep(atX: 80.37), width: 3.3)
        let firstCut = try XCTUnwrap(PencilDrawingChange(from: whole, to: cutOnce))
        let cutOnceReadBack = try PKDrawing(data: cutOnce.dataRepresentation())
        XCTAssertEqual(firstCut.reverting(cutOnceReadBack)?.strokes.count, 2, "Undo finds the cut strokes in the stored drawing.")

        let cutTwice = PixelEraserPass.erasing(cutOnceReadBack, along: sweep(atX: 120.91), width: 3.3)
        let secondCut = try XCTUnwrap(PencilDrawingChange(from: cutOnceReadBack, to: cutTwice))
        XCTAssertEqual(secondCut.changedStrokeCount, 6, "Each piece cut again is removed and its two pieces added.")
        let cutTwiceReadBack = try PKDrawing(data: cutTwice.dataRepresentation())
        let secondCutUndone = try XCTUnwrap(secondCut.reverting(cutTwiceReadBack))
        let secondCutUndoneReadBack = try PKDrawing(data: secondCutUndone.dataRepresentation())
        XCTAssertEqual(firstCut.reverting(secondCutUndoneReadBack)?.strokes.count, 2, "Pieces Undo built again are the pieces the first step made.")
        let redoneReadBack = try PKDrawing(data: XCTUnwrap(secondCut.reapplying(to: secondCutUndoneReadBack)).dataRepresentation())
        XCTAssertNotNil(secondCut.reverting(redoneReadBack), "Undo and redo go on finding their strokes.")
        let piecesOfFirstStroke = Array(cutOnceReadBack.strokes.prefix(2))
        XCTAssertNotNil(PencilDrawingChange(from: PKDrawing(strokes: [piecesOfFirstStroke[0]]), to: PKDrawing(strokes: [piecesOfFirstStroke[1]])),
                        "Two pieces of one stroke differ by their masks alone.")
    }

    /// PencilKit can give a cut stroke back with its outline begun at another corner and its points
    /// rounded to a hundredth: Undo still finds the stroke it recorded, but not another piece of it.
    func testUndoFindsACutStrokeWhoseMaskPencilKitChangedButNotAnotherPiece() throws {
        let corners = [CGPoint(x: 10.37, y: 20.11), CGPoint(x: 90.52, y: 20.11), CGPoint(x: 90.52, y: 60.83), CGPoint(x: 10.37, y: 60.83)]
        func strokeMasked(by outline: [CGPoint]) -> PKDrawing {
            let mask = UIBezierPath()
            mask.move(to: outline[0])
            for corner in outline.dropFirst() { mask.addLine(to: corner) }
            mask.close()
            strokeCount = 0
            let stroke = coloredStroke(atHeight: 40)
            return PKDrawing(strokes: [PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform, mask: mask, randomSeed: 3)])
        }
        let adding = try XCTUnwrap(PencilDrawingChange(from: PKDrawing(), to: strokeMasked(by: corners)))
        let begunElsewhereAndRounded = strokeMasked(by: Array(corners[2...] + corners[..<2]).map { corner in CGPoint(x: corner.x - 0.01, y: corner.y + 0.01) })
        XCTAssertEqual(adding.reverting(begunElsewhereAndRounded)?.strokes.count, 0, "The same outline begun at its third corner, a hundredth off.")
        let anotherPiece = strokeMasked(by: corners.map { corner in CGPoint(x: corner.x + 100, y: corner.y) })
        XCTAssertNil(adding.reverting(anotherPiece), "Another piece of the stroke lies in other bounds.")
        XCTAssertNil(adding.reverting(strokeMasked(by: corners.map { corner in CGPoint(x: corner.x, y: corner.y * 1.1) })))
    }

    // MARK: Helpers

    private func openNotebook(pageCount: Int) async throws -> PDFSession {
        let location = try makeHostedBlankNotebook(named: "InkHistory", pageCount: pageCount)
        locations.append(location)
        return try await PDFSession.open(location)
    }

    private func host(_ rootView: AnyView) throws -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: rootView)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        windows.append(window)
        return controller
    }

    private func editingCanvas(for page: PDFPage, in session: PDFSession) async throws -> PDFPageCanvasView {
        func coordinator() -> PDFAnnotationCoordinator? { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator }
        try await waitUntil { coordinator()?.editingCanvas(for: page) != nil }
        return try XCTUnwrap(coordinator()?.editingCanvas(for: page))
    }

    private var strokeCount = 0

    private func stroke(atHeight height: CGFloat) -> PKStroke {
        strokeCount += 1
        // Distinct creation dates tell otherwise identical strokes apart.
        let creationDate = Date(timeIntervalSinceReferenceDate: Double(strokeCount))
        let points = (0...10).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: CGFloat(50 + pointIndex * 10), y: height), timeOffset: Double(pointIndex) / 10,
                          size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: creationDate))
    }

    /// A stroke of the monoline pen, which PencilKit's stored drawing gives back as pen ink.
    private func monolineStroke(atHeight height: CGFloat) -> PKStroke {
        let stroke = coloredStroke(atHeight: height)
        return PKStroke(ink: PKInk(.monoline, color: stroke.ink.color), path: stroke.path)
    }

    /// A stroke as a Pencil draws it, at points between whole numbers, in a color made from a
    /// hex value as the fixed bar's colors are.
    private func coloredStroke(atHeight height: CGFloat) -> PKStroke {
        strokeCount += 1
        let creationDate = Date(timeIntervalSinceReferenceDate: 812_000_000.123456789 + Double(strokeCount))
        let points = (0...10).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 50.123456789 + CGFloat(pointIndex) * 10.333333333, y: height + sin(CGFloat(pointIndex)) * 3.7),
                          timeOffset: Double(pointIndex) / 60, size: CGSize(width: 2.345678, height: 2.345678), opacity: 1, force: 0.76543,
                          azimuth: 0.4321, altitude: 1.23456)
        }
        let color = UIColor(red: 212 / 255, green: 56 / 255, blue: 45 / 255, alpha: 1)
        return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: points, creationDate: creationDate))
    }

    /// A colored stroke the lasso moved and resized, which PencilKit keeps as its transform.
    private func movedStroke(atHeight height: CGFloat) -> PKStroke {
        let stroke = coloredStroke(atHeight: height)
        let transform = CGAffineTransform(a: 1.1234567891, b: 0, c: 0, d: 1.1234567891, tx: 12.3456789012, ty: -7.6543210987)
        return PKStroke(ink: stroke.ink, path: stroke.path, transform: transform, mask: nil)
    }

    /// A pixel eraser's path straight down across the strokes at a height of 100 to 141.
    private func sweep(atX positionX: CGFloat) -> [CGPoint] {
        (0...20).map { stepIndex in CGPoint(x: positionX + CGFloat(stepIndex) * 0.173, y: 70.29 + CGFloat(stepIndex) * 5.31) }
    }

    /// Each stroke arrives in its own touch event, whose end closes its undo group. Strokes
    /// set in code arrive within one turn of the run loop, so the test ends the turn.
    private func endEvent(of session: PDFSession) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(session.undoManager.groupingLevel, 0)
    }

    private func inkCount(on page: PDFPage) -> Int {
        page.annotations.filter { annotation in annotation.type == "Ink" }.count
    }

    private func attachScreenshot(of controller: UIViewController, named name: String) {
        guard let window = controller.view.window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in
            ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type)
        }
    }

}
#endif
