/**
 * File: PDFPageEraser.swift
 * -------------------------
 * Layer: UI
 * Description: What the eraser on a PDF page on the iPad takes besides ink: highlights, underlines and strikethroughs,
 *              and, as the object eraser, page shapes. Each disappears as it is passed over and is removed when the eraser
 *              lifts, as one step with the strokes erased in the same pass.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass
import PDFKit
import PencilKit
import GraphiteApple

/// Follows the eraser's touches on the pages' canvases, PencilKit's or Graphite's pixel eraser, chosen on the bar, in the
/// palette or by the Pencil's double tap. The eraser's own strokes are PencilKit's or `PixelEraserController`'s, untouched.
///
/// Text marks go with either eraser (the owner found no way to erase a highlight on 2026-11-17): a mark touched is hidden
/// at once, and the marks of a pass are removed as one step (`PDFSession.removeMarkups`).
///
/// Page shapes go with the object eraser alone, touched on their outline (`PDFShapeEraserPass`); the pixel
/// eraser leaves them, since a shape cannot be cut. While a pass may take shapes, the canvas's ink changes are not
/// recorded (`holdsInkForErasingPass`): ink, marks and shapes are recorded together once the eraser has lifted, so one
/// Undo puts all of them back. A protected PDF, and one with another device's version waiting for the ink, keeps its
/// shapes. A touch cancelled shows everything again.
@MainActor
final class PDFPageEraser {
    private let session: PDFSession
    private weak var pdfView: PDFView?
    /// The marks the pass went over, hidden until it lifts.
    private var erasedMarks: [(annotation: PDFAnnotation, page: PDFPage)] = []
    /// The shapes of the canvas's page the pass may take; nil for a pass that takes none.
    private var shapePass: PDFShapeEraserPass?
    /// The touched shapes PDFKit draws, hidden until the pass is recorded or given up.
    private var hiddenShapes: [PDFAnnotation] = []
    private weak var canvasOfPass: PDFPageCanvasView?
    private var lastWindowPoint: CGPoint?
    /// Records what a canvas shows as a change of its page's ink, unless another device's version waits for it.
    private let recordInk: (PDFPageCanvasView) -> Void

    /// How far from the eraser's point a mark or a shape is touched, in the screen's points.
    static let reachInScreenPoints: CGFloat = 6
    /// The distance between the points tested along a stroke, in the screen's points, so a quick stroke misses no line.
    static let sampleSpacingInScreenPoints: CGFloat = 4

    init(session: PDFSession, pdfView: PDFView, recordInk: @escaping (PDFPageCanvasView) -> Void) {
        self.session = session
        self.pdfView = pdfView
        self.recordInk = recordInk
    }

    /// Follows the eraser's touches on a page's canvas.
    func follow(_ canvas: PDFPageCanvasView) {
        let recognizer = PageEraserTouchRecognizer { [weak canvas] touch in
            guard let canvas else { return false }
            return canvas.isUserInteractionEnabled && canvas.chosenTool is PKEraserTool
                && TextHighlighterToolController.takesTouch(ofType: touch.type, fingersDraw: canvas.drawingPolicy == .anyInput)
                && !CanvasToolTouches.isHandResting(touch)
        } report: { [weak self, weak canvas] event in
            guard let canvas else { return }
            self?.handle(event, on: canvas)
        }
        canvas.addGestureRecognizer(recognizer)
    }

    func handle(_ event: PageEraserTouchRecognizer.Event, on canvas: PDFPageCanvasView) {
        switch event {
        case .touched(let windowPoint):
            if lastWindowPoint == nil { beginPass(on: canvas) }
            eraseAlong(to: windowPoint)
        case .lifted:
            lastWindowPoint = nil
            finishPass()
        case .cancelled:
            lastWindowPoint = nil
            cancelPass()
        }
    }

    private func beginPass(on canvas: PDFPageCanvasView) {
        // A pass still waiting for its turn to be recorded is recorded before the next begins.
        recordPass()
        canvasOfPass = canvas
        guard (canvas.chosenTool as? PKEraserTool)?.eraserType == .vector, !session.isProtected,
              session.versionWaitingForInk.version == nil, !canvas.isRestoringStoredInk, let page = canvas.page else { return }
        let overInk = canvas.overlayView?.objectsOverInkView
        let pass = PDFShapeEraserPass(page: page) { annotation in annotation.shouldDisplay || overInk?.draws(annotation) == true }
        guard !pass.hasNothingToTake else { return }
        shapePass = pass
        canvas.holdsInkForErasingPass = true
    }

    /// Erases at the points from the last one to `windowPoint`, a few screen points apart.
    private func eraseAlong(to windowPoint: CGPoint) {
        let start = lastWindowPoint ?? windowPoint
        lastWindowPoint = windowPoint
        let distance = hypot(windowPoint.x - start.x, windowPoint.y - start.y)
        let stepCount = max(Int((distance / Self.sampleSpacingInScreenPoints).rounded(.up)), 1)
        for step in 1...stepCount {
            let fraction = CGFloat(step) / CGFloat(stepCount)
            erase(at: CGPoint(x: start.x + (windowPoint.x - start.x) * fraction, y: start.y + (windowPoint.y - start.y) * fraction))
        }
    }

    private func erase(at windowPoint: CGPoint) {
        guard let pdfView else { return }
        let viewPoint = pdfView.convert(windowPoint, from: nil)
        guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
        let pagePoint = pdfView.convert(viewPoint, to: page)
        let reach = Self.reachInScreenPoints / max(pdfView.scaleFactor, 0.01)
        for annotation in page.annotations where annotation.shouldDisplay && PDFMarkupKind(annotationType: annotation.type) != nil {
            let isTouched = PDFMarkup.lineRectangles(of: annotation).contains { lineRectangle in
                lineRectangle.insetBy(dx: -reach, dy: -reach).contains(pagePoint)
            }
            guard isTouched else { continue }
            annotation.shouldDisplay = false
            erasedMarks.append((annotation, page))
        }
        // The eraser's ink goes from its own canvas's page alone, and so do the shapes.
        if page === canvasOfPass?.page, let touchedShapes = shapePass?.touch(at: pagePoint, reach: reach), !touchedShapes.isEmpty {
            hideTouchedShapes(newlyTouched: touchedShapes)
        }
    }

    /// Hides the shapes just touched: through the view that draws them over the ink, or through their annotations.
    private func hideTouchedShapes(newlyTouched: [PDFAnnotation]) {
        let overInk = canvasOfPass?.overlayView?.objectsOverInkView
        for annotation in newlyTouched where overInk?.draws(annotation) != true {
            annotation.shouldDisplay = false
            hiddenShapes.append(annotation)
        }
        overInk?.setCarriedObjectNames(Set((shapePass?.touched ?? []).compactMap(\.persistentName)))
    }

    /// Shows the shapes the pass hid, before they are removed or kept.
    private func showTouchedShapes() {
        canvasOfPass?.overlayView?.objectsOverInkView.setCarriedObjectNames([])
        for annotation in hiddenShapes { annotation.shouldDisplay = true }
        hiddenShapes = []
    }

    private func finishPass() {
        guard shapePass != nil else { return removeErasedMarks() }
        // PencilKit reports what the lifting touch erased in this turn: recorded in the next, ink and shapes are one step.
        Task { @MainActor [weak self] in self?.recordPass() }
    }

    /// Records the pass's ink, marks and shapes in one turn of the run loop, which the history makes one step.
    private func recordPass() {
        guard let pass = shapePass else { return }
        showTouchedShapes()
        shapePass = nil
        guard let canvas = canvasOfPass else { return }
        canvas.holdsInkForErasingPass = false
        recordInk(canvas)
        let removedOthers = !erasedMarks.isEmpty || canvas.recordsErasedInk
        canvas.recordsErasedInk = false
        removeErasedMarks()
        guard !pass.touched.isEmpty, let page = canvas.page, session.versionWaitingForInk.version == nil else { return }
        do {
            for annotation in pass.touched where annotation.page === page {
                try session.changeShape(annotation, on: page, to: nil, actionName: pass.touched.count == 1 ? "Delete Shape" : "Delete Shapes")
            }
            if removedOthers { session.undoManager.setActionName("Erase") }
        } catch {
            session.reportFailedChange(error)
        }
    }

    private func cancelPass() {
        for (annotation, _) in erasedMarks { annotation.shouldDisplay = true }
        erasedMarks = []
        guard shapePass != nil else { return }
        showTouchedShapes()
        shapePass = nil
        canvasOfPass?.holdsInkForErasingPass = false
        if let canvasOfPass { recordInk(canvasOfPass) }
        canvasOfPass?.recordsErasedInk = false
    }

    /// The marks touched are removed as one step, shown again first so the step keeps them as they were.
    private func removeErasedMarks() {
        let marks = erasedMarks
        erasedMarks = []
        guard !marks.isEmpty else { return }
        for (annotation, _) in marks { annotation.shouldDisplay = true }
        do { try session.removeMarkups(marks) } catch { session.errorMessage.report(error) }
    }
}

/// Follows one touch on a page's canvas for `PDFPageEraser`, never taking part: it never recognizes, never cancels,
/// delays or prevents a touch, and nothing prevents it, so the eraser erases ink as if it were not there. `follows`
/// decides at each touch's start whether it is the eraser's.
///
/// Once every touch has lifted it fails, whether it followed one or not: UIKit resets the recognizers a touch had only when all
/// of them are done, so one left waiting kept the lasso from the next loop (HUNT-1222).
final class PageEraserTouchRecognizer: UIGestureRecognizer {
    enum Event {
        /// The touch is at this point, in the window.
        case touched(CGPoint)
        case lifted
        case cancelled
    }

    private let follows: (UITouch) -> Bool
    private let report: (Event) -> Void
    private weak var followedTouch: UITouch?
    private var touchesDown: Set<ObjectIdentifier> = []

    init(follows: @escaping (UITouch) -> Bool, report: @escaping (Event) -> Void) {
        self.follows = follows
        self.report = report
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        touchesDown.formUnion(touches.map(ObjectIdentifier.init))
        for touch in touches where followedTouch == nil && follows(touch) {
            followedTouch = touch
            report(.touched(touch.location(in: nil)))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let followedTouch, touches.contains(followedTouch) else { return }
        for sample in event.coalescedTouches(for: followedTouch) ?? [followedTouch] { report(.touched(sample.location(in: nil))) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let followedTouch, touches.contains(followedTouch) else { return failOnceNoTouchIsDown(without: touches) }
        report(.touched(followedTouch.location(in: nil)))
        report(.lifted)
        self.followedTouch = nil
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let followedTouch, touches.contains(followedTouch) else { return failOnceNoTouchIsDown(without: touches) }
        report(.cancelled)
        self.followedTouch = nil
        state = .failed
    }

    private func failOnceNoTouchIsDown(without liftedTouches: Set<UITouch>) {
        touchesDown.subtract(liftedTouches.map(ObjectIdentifier.init))
        if touchesDown.isEmpty { state = .failed }
    }

    override func reset() {
        super.reset()
        // A touch still followed when UIKit resets the recognizer ended unreported: its marks show again.
        if followedTouch != nil { report(.cancelled) }
        followedTouch = nil
        touchesDown = []
    }
}
#endif
