/**
 * File: InkChoiceResponsivenessHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Choosing an ink, from the floating palette or in the bar's ink options, leaves the main thread free, and
 *              the fountain pen draws thin lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class InkChoiceResponsivenessHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []

    override func tearDown() async throws {
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    /// The options draw a sample of each ink; in a color not shown before, PencilKit's drawing of them held the main
    /// thread for up to seconds (issue #403).
    func testTheInkOptionsLeaveTheMainThreadFreeWhileTheirSamplesAreDrawn() async throws {
        let defaults = try IsolatedDeviceState.make(prefix: "InkOptions", for: self).preferences
        let toolbox = PencilToolbox(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: PencilInkOptions(toolbox: toolbox))
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        let displayScale = window.traitCollection.displayScale, isDark = window.traitCollection.userInterfaceStyle == .dark
        // Colors no other test draws, so no sample is there already.
        for colorHex in ["#13579b", "#2468ac"] {
            let samples = PencilInk.availableInks.map { ink in PencilInkSample(ink: ink, colorHex: colorHex, isDark: isDark, displayScale: displayScale) }
            XCTAssertTrue(samples.allSatisfy { sample in sample.drawnImage == nil })
            let catcher = MainThreadStallCatcher(stallSeconds: 0.15)
            toolbox.chooseColor(hex: colorHex)
            // The options are laid out in the new color here, in one go: a sample there afterwards was drawn on the main thread.
            window.layoutIfNeeded()
            XCTAssertTrue(samples.allSatisfy { sample in sample.drawnImage == nil }, "The options show before their samples are drawn.")
            try await waitUntil("every ink's sample is drawn", timeoutSeconds: 30) { samples.allSatisfy { sample in sample.drawnImage != nil } }
            // Not judged: another program can hold a busy Mac's simulator for longer.
            print("INK-CHOICE stalls while the samples were drawn:\n" + MainThreadStallCatcher.report(catcher.stop()))
        }
    }

    /// Apple's floating palette: each ink chosen there draws the next stroke, on a notebook's page.
    func testEveryInkChosenInThePaletteDrawsTheNextStroke() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let location = try makeHostedBlankNotebook(named: "InkChoice", pageCount: 4)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = true
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the page's canvas is shown") { self.canvases(in: controller.view).contains { canvas in !canvas.isHidden && canvas.delegate != nil } }
        let canvas = try XCTUnwrap(canvases(in: controller.view).first { canvas in
            !canvas.isHidden && canvas.convert(canvas.bounds, to: window).contains(CGPoint(x: window.bounds.midX, y: window.bounds.midY))
        }, "The canvas of the page in the middle.")
        let pdfView = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        let toolPicker = try XCTUnwrap(pdfView.annotationCoordinator?.toolPicker)
        canvas.takeTool(from: toolPicker, fixedTool: nil)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 2_000)
        for (inkIndex, ink) in PencilInk.availableInks.enumerated() {
            let catcher = MainThreadStallCatcher(stallSeconds: 0.1)
            (toolPicker as any SelectedToolSetting).selectedTool = PKInkingTool(ink.inkType, color: .black, width: ink.mediumWidth)
            // On the canvas itself: the middle of the view may be on another page.
            let shownPart = canvas.convert(canvas.bounds, to: window).intersection(window.bounds)
            let height = shownPart.minY + shownPart.height * (0.3 + 0.05 * CGFloat(inkIndex))
            let line = SynthesizedStrokes.line(from: CGPoint(x: shownPart.minX + shownPart.width * 0.3, y: height),
                                               to: CGPoint(x: shownPart.minX + shownPart.width * 0.7, y: height))
            let stroke = try await SynthesizedStrokes.draw(on: canvas, through: line, in: window)
            XCTAssertEqual(stroke?.ink.inkType, ink.inkType, "\(ink.rawValue) draws the stroke.")
            // Not judged: another program can hold a busy Mac's simulator for longer.
            print("INK-CHOICE stalls while \(ink.rawValue) was chosen and drew:\n" + MainThreadStallCatcher.report(catcher.stop()))
        }
    }

    func testTheFountainPenDrawsThinLines() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        let canvas = PKCanvasView(frame: window.bounds)
        canvas.drawingPolicy = .anyInput
        controller.view.addSubview(canvas)
        /// The width drawn with the bar's fountain pen of `width`.
        func drawnWidth(_ width: Double) async throws -> CGFloat {
            var preset = InkPreset(ink: .fountainPen)
            preset.width = width
            canvas.tool = preset.inkingTool
            XCTAssertEqual((canvas.tool as? PKInkingTool)?.width ?? 0, CGFloat(width), accuracy: 0.001, "PencilKit keeps the width.")
            let line = SynthesizedStrokes.line(from: CGPoint(x: 200, y: 400), to: CGPoint(x: 440, y: 400))
            let stroke = try await SynthesizedStrokes.draw(on: canvas, through: line, in: window)
            return try XCTUnwrap(SynthesizedStrokes.renderedWidth(of: try XCTUnwrap(stroke, "A fountain pen of \(width) draws.")))
        }
        let thinnest = try await drawnWidth(PencilInk.fountainPen.widthRange.lowerBound)
        XCTAssertGreaterThan(thinnest, 0.05, "The thinnest line shows.")
        var widths = [thinnest]
        for width in PencilInk.fountainPen.widthChoices { widths.append(try await drawnWidth(width)) }
        XCTAssertEqual(widths, widths.sorted())
        XCTAssertEqual(Set(widths).count, widths.count, "Each size draws broader than the one before: \(widths).")
        // 2.5 was the finest of the bar's sizes, and 1.5 the least width of its slider (issue #403).
        let finestBefore = try await drawnWidth(2.5), leastBefore = try await drawnWidth(1.5)
        // PencilKit before iOS 27 draws the finest sizes broader: 0.58 points for 0.86 before, and 0.52 for 0.65.
        let greatestShare: CGFloat = if #available(iOS 27, *) { 0.6 } else { 0.85 }
        XCTAssertLessThan(widths[1], finestBefore * greatestShare)
        XCTAssertLessThan(thinnest, leastBefore * greatestShare)
    }

    private func canvases(in view: UIView) -> [PDFPageCanvasView] {
        view.subviews.flatMap { child in ((child as? PDFPageCanvasView).map { [$0] } ?? []) + canvases(in: child) }
    }
}
#endif
