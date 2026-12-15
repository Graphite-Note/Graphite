/**
 * File: InkBlinkHostedTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Hosted tests of ink that must never blink on the iPad: a canvas given a new drawing, a new size or zoom
 *              stays covered by a picture of itself until PencilKit has drawn it, the page's stored ink handed from the
 *              PDF's annotations to its canvas keeps the annotations shown until then, and the first stroke after a
 *              zoom has a picture of the opaque ink under it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 15/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

/// Reported 2026-12-15: "ink blinking when I write, very often; sometimes the ink disappears and comes back". Seen in
/// simulator recordings the same day: a page's canvas given its stored ink showed no ink for about 55 ms, then faded
/// it in, as the page's annotations were hidden in the turn the drawing was set; and the first stroke after a zoom
/// dropped a tile of the ink for two to four frames. Nothing here plays sound.
@MainActor
final class InkBlinkHostedTests: XCTestCase {
    private static let storedStrokeCount = 40
    private var temporaryLocations: [URL] = []
    private var windows: [UIWindow] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    private func stroke(atHeight height: CGFloat, creationSeconds: TimeInterval) -> PKStroke {
        let points = (0..<12).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + CGFloat(pointIndex) * 10, y: height), timeOffset: Double(pointIndex) / 120, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: creationSeconds)))
    }

    private func storedDrawing() -> PKDrawing {
        PKDrawing(strokes: (0..<Self.storedStrokeCount).map { strokeIndex in
            stroke(atHeight: 20 + CGFloat(strokeIndex) * 5, creationSeconds: 1_000 + TimeInterval(strokeIndex))
        })
    }

    /// A canvas with ink in a window of its own, inside a container view as a page's overlay holds it.
    private func canvasInAWindow() async throws -> HistoryCanvasView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 600, height: 600)
        let container = UIView(frame: window.bounds)
        let canvas = HistoryCanvasView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        container.addSubview(canvas)
        let controller = UIViewController()
        controller.view.addSubview(container)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        canvas.drawing = storedDrawing()
        // A view is pictured from what the screen last showed: none before the window's first frame.
        try await waitUntil("the window has drawn the canvas", pollingIntervalSeconds: 0.005) { canvas.snapshotView(afterScreenUpdates: false) != nil }
        return canvas
    }

    /// A report that PencilKit drew the canvas does not take the cover away at once: the tiles it drew fade in over about
    /// 100 ms, and the report can be the drawing before's. The cover goes a moment after, and what waited for the canvas
    /// runs then, not before.
    func testTheCoverStaysUntilTheCanvasIsDrawnAndFadedIn() async throws {
        let canvas = try await canvasInAWindow()
        var uncoveredCount = 0
        canvas.coverUntilRendered { uncoveredCount += 1 }
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes.dropLast())
        XCTAssertTrue(canvas.isCoveredWhileRendering, "The canvas as it was shows while PencilKit draws the new drawing.")
        XCTAssertNotNil(canvas.layer.mask, "and the canvas's own content is hidden under it, so no translucent stroke shows twice")

        canvas.drawingDidFinishRendering()
        XCTAssertTrue(canvas.isCoveredWhileRendering, "The tiles fade in after the report: the cover stays meanwhile.")
        XCTAssertEqual(uncoveredCount, 0)

        try await waitUntil("the cover goes once PencilKit's tiles have faded in", pollingIntervalSeconds: 0.005) { !canvas.isCoveredWhileRendering }
        XCTAssertEqual(uncoveredCount, 1, "What waited for the canvas runs once, as the cover goes.")
        XCTAssertNil(canvas.layer.mask)
    }

    /// A stroke begun while the canvas is covered shows at once: the mask that hides the canvas under the picture goes,
    /// and the picture stays over the ink until the canvas is drawn.
    func testAStrokeBegunUnderTheCoverShowsAtOnce() async throws {
        let canvas = try await canvasInAWindow()
        canvas.coverUntilRendered()
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes.dropLast())
        XCTAssertNotNil(canvas.layer.mask)

        canvas.toolUseDidBegin()
        XCTAssertNil(canvas.layer.mask, "The stroke under way is not hidden under the cover's mask.")
        XCTAssertTrue(canvas.isCoveredWhileRendering, "The picture of the ink stays until PencilKit has drawn it.")
        try await waitUntil("the cover goes by itself", timeoutSeconds: 2) { !canvas.isCoveredWhileRendering }
    }

    /// The first stroke after the canvas was laid out again, at a new size, zoom or part of its page, has a picture of
    /// the opaque ink on screen under it for a few frames, drawn once the layout settled; the strokes after it have none.
    /// The highlighter is left out of the picture: shown twice, a highlight went darker.
    func testTheFirstStrokeAfterALayoutHasAPictureOfTheOpaqueInkUnderIt() async throws {
        let canvas = try await canvasInAWindow()
        canvas.laidOutAgain()
        XCTAssertTrue(canvas.isCoveredWhileRendering, "Laid out again, the canvas is covered until PencilKit has drawn it.")
        canvas.drawingDidFinishRendering()
        try await waitUntil("the layout's cover goes once the tiles have faded in", pollingIntervalSeconds: 0.005) { !canvas.isCoveredWhileRendering }
        try await waitUntil("the picture of the opaque ink is drawn once the layout settled") { canvas.hasPictureForTheNextStroke }

        canvas.toolUseDidBegin()
        XCTAssertTrue(canvas.isUnderlaidWhileRendering, "The first stroke after the layout has the opaque ink pictured under it.")
        let underlay = try XCTUnwrap(canvas.superview?.subviews.first { subview in subview !== canvas } as? UIImageView)
        XCTAssertLessThan(try XCTUnwrap(canvas.superview?.subviews.firstIndex(of: underlay)),
                          try XCTUnwrap(canvas.superview?.subviews.firstIndex(of: canvas)), "under the canvas, so the stroke stays over everything")
        let laid = ContinuousClock.now
        try await waitUntil("the picture goes after a few frames", pollingIntervalSeconds: 0.005) { !canvas.isUnderlaidWhileRendering }
        XCTAssertLessThan(ContinuousClock.now - laid, .milliseconds(400))

        canvas.toolUseDidBegin()
        XCTAssertFalse(canvas.isUnderlaidWhileRendering, "A stroke after that has none.")
    }

    /// A canvas covering part of a PDF page, moved to another part by a fast scroll, is not covered by a picture of the
    /// part it covered before when that does not hold what is on screen, and a cover already laid goes: the empty mask
    /// hid the ink of the part scrolled to until the cover expired (HUNT-433, a fling to a zoomed page's bottom edge
    /// showed its ink 0.5 s after the scroll stopped). A part on screen inside the picture keeps the cover.
    func testACoverWhosePictureMissesWhatIsOnScreenIsNotLaid() async throws {
        let canvas = try await canvasInAWindow()
        canvas.laidOutAgain(showing: CGRect(x: 100, y: 100, width: 300, height: 300))
        XCTAssertTrue(canvas.isCoveredWhileRendering, "What is on screen lies inside the picture: the canvas is covered.")

        canvas.laidOutAgain(showing: CGRect(x: 100, y: 500, width: 300, height: 300))
        XCTAssertFalse(canvas.isCoveredWhileRendering, "Scrolled past the picture, the cover goes.")
        XCTAssertNil(canvas.layer.mask, "The canvas shows what PencilKit draws for the part scrolled to.")

        canvas.laidOutAgain(showing: CGRect(x: 100, y: 500, width: 300, height: 300))
        XCTAssertFalse(canvas.isCoveredWhileRendering, "No cover is laid whose picture misses what is on screen.")
    }

    /// Only ink that looks the same drawn twice goes into the picture under the stroke: never the highlighter, the
    /// pencil's grain, or a translucent color.
    func testOnlyOpaqueInkIsPicturedUnderTheFirstStroke() {
        XCTAssertTrue(HistoryCanvasView.isOpaque(PKInk(.pen, color: .black)))
        XCTAssertTrue(HistoryCanvasView.isOpaque(PKInk(.monoline, color: .systemBlue)))
        XCTAssertFalse(HistoryCanvasView.isOpaque(PKInk(.marker, color: .systemYellow)))
        XCTAssertFalse(HistoryCanvasView.isOpaque(PKInk(.pencil, color: .black)))
        XCTAssertFalse(HistoryCanvasView.isOpaque(PKInk(.pen, color: UIColor.black.withAlphaComponent(0.5))))
    }

    /// A page's stored ink, decoded away from the main thread, shows on the PDF's annotations until its canvas has drawn
    /// it: the annotations stay shown while the canvas is covered, and are hidden as the cover goes. Until 2026-12-15
    /// they were hidden in the turn the drawing was set, and the page showed no ink for the frames PencilKit drew none.
    func testStoredInkStaysShownUntilThePagesCanvasHasDrawnIt() async throws {
        let location = try makeHostedBlankNotebook(named: "InkBlinkStoredInk", pageCount: 2)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: page.bounds(for: .cropBox).size)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
        try session.apply(.updateInk(tracker.update(for: storedDrawing(), pageIndex: 0, coordinates: coordinates)))
        try await session.save()
        session.isWriting = true
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        let inkAnnotations = { page.annotations.filter { annotation in annotation.type == "Ink" } }
        XCTAssertFalse(inkAnnotations().isEmpty)

        // Every turn from the PDF's view being made until the canvas shows the stored ink: whenever the annotations are
        // hidden, the canvas has the ink and is not waiting to draw it.
        var sawTheHandover = false
        var hiddenBeforeDrawn: [String] = []
        try await waitUntil("the first page's canvas shows its stored ink, drawn", timeoutSeconds: 20, pollingIntervalSeconds: 0.005) {
            guard let pdfView = session.pdfView as? GraphitePDFDisplayView, let coordinator = pdfView.annotationCoordinator,
                  let canvas = coordinator.canvasesByPage[ObjectIdentifier(page)] else { return false }
            let annotationsHidden = inkAnnotations().allSatisfy { annotation in !annotation.shouldDisplay }
            if canvas.keepsInkAnnotationsUntilDrawn { sawTheHandover = true }
            if annotationsHidden, canvas.isRestoringStoredInk || canvas.keepsInkAnnotationsUntilDrawn {
                hiddenBeforeDrawn.append("restoring \(canvas.isRestoringStoredInk), waits \(canvas.keepsInkAnnotationsUntilDrawn)")
            }
            return !canvas.isRestoringStoredInk && !canvas.keepsInkAnnotationsUntilDrawn && !canvas.isCoveredWhileRendering
                && canvas.drawing.strokes.count == Self.storedStrokeCount && annotationsHidden
        }
        XCTAssertTrue(sawTheHandover, "The canvas waited to be drawn before the annotations were hidden.")
        XCTAssertEqual(hiddenBeforeDrawn, [], "The annotations were never hidden before the canvas had drawn the stored ink.")
    }
}
#endif
