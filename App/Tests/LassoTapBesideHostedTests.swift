/**
 * File: LassoTapBesideHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A tap beside what the lasso took lets go of it, with the Pencil and with a finger, on the page and
 *              beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteApple
@testable import GraphiteUI

/// Issue #403, comment of 2026-12-25: while only the Pencil draws, a finger's tap beside the selection did nothing.
@MainActor
final class LassoTapBesideHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []

    override func tearDown() async throws {
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    private func tap(_ point: CGPoint, in window: UIWindow, touchType: UITouch.TouchType) async throws {
        let touches = SynthesizedTouches(window: window, touchType: touchType)
        touches.begin(at: [point])
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 40)
        touches.end()
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 700)
    }

    func testATapBesideTheSelectionEndsIt() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let restoreFingers = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.drawsWithFinger)
        defer { restoreFingers() }
        let location = try makeHostedBlankNotebook(named: "LassoTapBeside", pageCount: 2)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = true
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let view = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        let page = try XCTUnwrap(session.document.page(at: 0))
        try await waitUntil("the page's canvas shows") { view.annotationCoordinator?.editingCanvas(for: page)?.window === window }
        let canvas = try XCTUnwrap(view.annotationCoordinator?.editingCanvas(for: page))
        try await SynthesizedStrokes.waitForCanvasToDrawAtTheZoom(of: canvas, in: view)
        // Zoomed out, there is grey beside the page.
        view.autoScales = false
        view.scaleFactor = view.scaleFactorForSizeToFit * 0.7
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 700)
        let pageRect = view.convert(view.convert(page.bounds(for: .cropBox), from: page), to: window)
        let inkMiddle = CGPoint(x: pageRect.midX, y: pageRect.minY + pageRect.height * 0.3)
        let line = SynthesizedStrokes.line(from: CGPoint(x: inkMiddle.x - 60, y: inkMiddle.y), to: CGPoint(x: inkMiddle.x + 60, y: inkMiddle.y))
        let stroke = try await SynthesizedStrokes.draw(on: canvas, through: line, in: window, touchType: .pencil)
        XCTAssertNotNil(stroke)
        canvas.selectsInk = true
        let lasso = canvas.inkSelection
        let besideTheInk = CGPoint(x: pageRect.midX + 60, y: pageRect.minY + pageRect.height * 0.6)
        // Far below the ink: on an iPhone the selection's bar is as wide as the page and reaches past its edge.
        let besideThePage = CGPoint(x: pageRect.minX - 24, y: pageRect.minY + pageRect.height * 0.85)
        XCTAssertGreaterThan(besideThePage.x, view.convert(view.bounds, to: window).minX)
        let blankArea = [CGPoint(x: 40, y: 500), CGPoint(x: 180, y: 500), CGPoint(x: 180, y: 600), CGPoint(x: 40, y: 600)]
        for (touchName, touchType, point) in [("Pencil on the page", UITouch.TouchType.pencil, besideTheInk), ("finger on the page", .direct, besideTheInk),
                                              ("finger beside the page", .direct, besideThePage)] {
            lasso.select([0])
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
            XCTAssertTrue(lasso.hasSelection)
            XCTAssertFalse(FloatingSelectionToolbar.contains(window.hitTest(point, with: nil)), "The selection's bar is not in the way, \(touchName).")
            try await tap(point, in: window, touchType: touchType)
            XCTAssertFalse(lasso.hasSelection, "Ink, \(touchName).")
            lasso.clearSelection()

            lasso.selectContents(enclosedBy: blankArea)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
            XCTAssertTrue(lasso.isShowingLassoedArea)
            try await tap(point, in: window, touchType: touchType)
            XCTAssertFalse(lasso.isShowingLassoedArea, "A marked area, \(touchName).")
            lasso.clearSelection()
        }
        XCTAssertEqual(canvas.drawing.strokes.count, 1, "The taps draw nothing and change nothing.")
        // Two quick taps let go of it and leave the zoom: PDFKit took the two for a double tap, and zoomed the page.
        let scaleBefore = view.scaleFactor
        lasso.selectContents(enclosedBy: blankArea)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        for _ in 0..<2 {
            let touches = SynthesizedTouches(window: window)
            touches.begin(at: [besideTheInk])
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 40)
            touches.end()
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 80)
        }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 700)
        XCTAssertFalse(lasso.isShowingLassoedArea)
        XCTAssertEqual(view.scaleFactor, scaleBefore, accuracy: 0.001)
        // A finger on the selection itself leaves it.
        lasso.select([0])
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
        try await tap(inkMiddle, in: window, touchType: .direct)
        XCTAssertTrue(lasso.hasSelection)
    }
}
#endif
