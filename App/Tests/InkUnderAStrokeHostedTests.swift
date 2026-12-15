/**
 * File: InkUnderAStrokeHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Hosted tests of what must wait for a stroke on a PDF page on the iPad: a save compares no strokes
 *              while one is drawn, a page's canvas is not laid out again under it, a page PDFKit stops displaying while
 *              it is still on screen keeps its scale and hides its new strokes' annotations, and the Pencil's first
 *              touch on a page being read is not taken for a stuck gesture (HUNT-428, HUNT-429, HUNT-432).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import PencilKit
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

/// Found on 2026-12-15 reading the code while hunting HUNT-425's blinking ink. Nothing here plays sound.
@MainActor
final class InkUnderAStrokeHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []
    private var windows: [UIWindow] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    private func pen() -> PencilToolSelection {
        var preset = InkPreset(ink: .monoline)
        preset.width = 2
        return PencilToolSelection(kind: .ink, preset: preset, erasesWholeStrokes: true, eraserWidth: 6, isRulerActive: false)
    }

    /// A blank page of 500 by 800 points open for writing in a PDF view, its first page's canvas, and the window.
    private func hostedPage(named name: String) async throws -> (PDFSession, PDFPageCanvasView, PDFView, UIWindow) {
        let location = hostedTemporaryLocation(named: name).appendingPathExtension("pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 500, height: 800)).pdfData { context in
            context.beginPage()
            context.beginPage()
        }.write(to: location)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = true
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        controller.view.layoutIfNeeded()
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        try await waitUntil("the first page's canvas is shown") {
            guard let coordinator = (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator,
                  let canvas = coordinator.canvasesByPage[ObjectIdentifier(firstPage)] else { return false }
            return canvas.window === window && !canvas.isRestoringStoredInk && canvas.delegate === coordinator && canvas.bounds.width > 0
        }
        let pdfView = try XCTUnwrap(session.pdfView)
        let canvas = try XCTUnwrap((pdfView as? GraphitePDFDisplayView)?.annotationCoordinator?.canvasesByPage[ObjectIdentifier(firstPage)])
        try await SynthesizedStrokes.waitForCanvasToDrawAtTheZoom(of: canvas, in: pdfView)
        canvas.takeTool(from: PKToolPicker(), fixedTool: pen())
        return (session, canvas, pdfView, window)
    }

    /// A short line across the middle of the canvas's part of the screen, in the window's points.
    private func line(across canvas: PDFPageCanvasView, in window: UIWindow, offset: CGFloat = 0) -> [CGPoint] {
        let shown = canvas.convert(canvas.bounds, to: window).intersection(window.bounds)
        return SynthesizedStrokes.line(from: CGPoint(x: shown.midX - 80, y: shown.midY + offset), to: CGPoint(x: shown.midX + 80, y: shown.midY + offset))
    }

    // MARK: HUNT-428

    /// An autosave while a stroke is drawn compared every stroke of the page on the main actor, a hitch in the stroke.
    /// The save leaves the canvas alone, and the stroke is recorded and saved after it arrives.
    func testASaveWhileAStrokeIsDrawnComparesNoStrokesAndTheStrokeIsSavedAfterItArrives() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (session, canvas, _, window) = try await hostedPage(named: "SaveDuringAStroke")
        let coordinator = try XCTUnwrap(canvas.annotationCoordinator)
        let earlier = try await SynthesizedStrokes.draw(on: canvas, through: line(across: canvas, in: window, offset: -60), in: window)
        XCTAssertNotNil(earlier)
        try await session.save()

        var comparisonsDuringTheSave = -1
        let stroke = try await SynthesizedStrokes.draw(on: canvas, through: line(across: canvas, in: window, offset: 60), in: window, midway: {
            XCTAssertTrue(canvas.hasStrokeUnderWay)
            XCTAssertTrue(canvas.mayHoldUnrecordedInk, "The drawing gesture marks the canvas as it moves.")
            let comparisonsBefore = coordinator.everyStrokeComparisonCount
            try await session.save()
            comparisonsDuringTheSave = coordinator.everyStrokeComparisonCount - comparisonsBefore
        })
        XCTAssertNotNil(stroke)
        XCTAssertEqual(comparisonsDuringTheSave, 0, "The save compared no strokes while one was drawn.")
        try await session.save()
        XCTAssertFalse(session.hasUnsavedChanges)
        let page = try XCTUnwrap(canvas.page)
        let saved = try XCTUnwrap(PDFInkGroups.editableGroup(on: page).flatMap(PDFPageInkTracker.restoring)?.drawing)
        XCTAssertEqual(saved.strokes.count, 2, "Both strokes are recorded and saved.")
    }

    // MARK: HUNT-429

    /// PDFKit can stop displaying a page's view it keeps on screen, as it cycles the views of pages during a zoom. The
    /// page went to scale 1 at once, on screen; the health check counted it as shown again at that scale; and its new
    /// strokes' annotations showed beside the canvas's strokes until then.
    func testAPageStillOnScreenThatPDFKitStopsDisplayingKeepsItsScaleAndHidesItsNewStrokes() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (_, canvas, pdfView, window) = try await hostedPage(named: "PageLeftOnScreen")
        let coordinator = try XCTUnwrap(canvas.annotationCoordinator)
        let page = try XCTUnwrap(canvas.page)
        let overlay = try XCTUnwrap(canvas.overlayView)
        let scaleOnScreen = overlay.renderingScale
        XCTAssertNotEqual(scaleOnScreen, 1, accuracy: 0.01, "The page is drawn at the zoom of an iPad's window, not at 1.")
        XCTAssertTrue(overlay.showsAnyOfThePage)

        coordinator.pdfView(pdfView, willEndDisplayingOverlayView: overlay, for: page)
        XCTAssertFalse(coordinator.isDisplaying(page))
        XCTAssertEqual(overlay.renderingScale, scaleOnScreen, "Still on screen, the page keeps its scale.")

        let stroke = try await SynthesizedStrokes.draw(on: canvas, through: line(across: canvas, in: window), in: window)
        XCTAssertNotNil(stroke)
        let inkAnnotations = page.annotations.filter { annotation in annotation.type == "Ink" }
        XCTAssertFalse(inkAnnotations.isEmpty, "The stroke is written to the page.")
        XCTAssertTrue(inkAnnotations.allSatisfy { annotation in !annotation.shouldDisplay }, "Hidden under the canvas that shows the stroke.")

        _ = coordinator.repairCanvases()
        XCTAssertTrue(coordinator.isDisplaying(page), "Counted as shown again.")
        XCTAssertEqual(overlay.renderingScale, PDFPageOverlayView.renderingScale(forZoom: pdfView.scaleFactor), accuracy: 0.01,
                       "With the scale of a page on screen.")
        XCTAssertEqual(overlay.canvasPixelBudget, PDFCanvasShownRegion.maximumCanvasPixelCount)
    }

    /// A memory warning gives the pages on screen a smaller budget, which laid their canvases out at the next pass,
    /// possibly under a stroke. With a touch down on the canvas the layout waits for the lift.
    func testAMemoryWarningWhileATouchIsDownLaysTheCanvasOutAfterTheLift() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason, "UIKit lets the test make touches.")
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (_, canvas, pdfView, window) = try await hostedPage(named: "MemoryWarningDuringAStroke")
        let overlay = try XCTUnwrap(canvas.overlayView)
        // At four times, the page takes more than a quarter of the canvases' budget, which a memory warning leaves.
        pdfView.scaleFactor = 4
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 600)
        try await SynthesizedStrokes.waitForCanvasToDrawAtTheZoom(of: canvas, in: pdfView)
        let regionBefore = overlay.shownRegion
        let canvasSizeBefore = canvas.bounds.size

        let touches = SynthesizedTouches(window: window, touchType: SynthesizedTouches.canMakePencilTouches ? .pencil : .direct)
        let shown = canvas.convert(canvas.bounds, to: window).intersection(window.bounds)
        touches.begin(at: [CGPoint(x: shown.midX, y: shown.midY)])
        guard canvas.drawingGestureRecognizer.numberOfTouches > 0 || PencilActivity.isPencilTouching(at: PencilActivity.now) else {
            touches.end()
            XCTFail("The made touch reached neither the canvas's drawing nor the Pencil's activity.")
            return
        }
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        window.layoutIfNeeded()
        XCTAssertEqual(overlay.shownRegion, regionBefore, "The canvas is not laid out again while the touch is down.")
        XCTAssertEqual(canvas.bounds.size, canvasSizeBefore)

        touches.end()
        try await waitUntil("the canvas takes the smaller budget after the lift") {
            overlay.canvasPixelBudget < PDFCanvasShownRegion.maximumCanvasPixelCount && overlay.shownRegion != regionBefore
        }
        XCTAssertLessThan(overlay.shownRegion.width * overlay.shownRegion.height, regionBefore.width * regionBefore.height)
    }

    // MARK: HUNT-432

    /// The Pencil's first touch on a page being read is handed to the canvas's drawing recognizer, which then draws with
    /// no touch of its own; the health check took it for a stuck gesture and cut off a long first stroke.
    func testADrawingRecognizerFedThePencilsFirstTouchIsNotTakenForAStuckGesture() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason, "UIKit lets the test make touches.")
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        windows.append(window)
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        let page = UIView(frame: window.bounds)
        controller.view.addSubview(page)
        // Away from the touch, as UIKit gives a recognizer only the touches on its own view.
        let canvasCorner = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        controller.view.addSubview(canvasCorner)
        let drawing = HandedTouchRecognizer(target: nil, action: nil)
        canvasCorner.addGestureRecognizer(drawing)
        let pencilTouchDown = PencilTouchDownRecognizer(target: nil, action: nil)
        pencilTouchDown.drawingRecognizerUnderTouch = { _ in drawing }
        page.addGestureRecognizer(pencilTouchDown)

        let touches = SynthesizedTouches(window: window)
        let point = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        touches.begin(at: [point])
        await touches.slide(to: [CGPoint(x: point.x + 40, y: point.y + 10)], steps: 4)
        XCTAssertTrue(pencilTouchDown.state == .began || pencilTouchDown.state == .changed)
        XCTAssertTrue(drawing.isUnderWayWithoutTouches, "Fed by the Pencil's first touch, the drawing recognizer counts no touch of its own.")
        XCTAssertTrue(PDFPaneHealthMonitor.recognizersUnderWayWithoutTouches(among: [pencilTouchDown, drawing]).isEmpty,
                      "Not stuck while the touch it was handed is down.")

        touches.end()
        try await waitUntil("the touch has lifted") { pencilTouchDown.state != .began && pencilTouchDown.state != .changed }
        drawing.state = .changed // As one left drawing by a touch that never ended for it.
        XCTAssertEqual(PDFPaneHealthMonitor.recognizersUnderWayWithoutTouches(among: [pencilTouchDown, drawing]).map(ObjectIdentifier.init),
                       [ObjectIdentifier(drawing)], "With no touch down, one left under way is still found.")
    }
}

/// A drawing recognizer as PencilKit's takes the touches `PencilTouchDownRecognizer` hands it: under way from the first,
/// with none of them counted as its own.
private final class HandedTouchRecognizer: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible { state = .began }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .began || state == .changed { state = .changed }
    }
}
#endif
