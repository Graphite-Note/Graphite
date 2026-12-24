/**
 * File: MacPDFPointerInkTool.swift
 * --------------------------------
 * Layer: UI
 * Description: The Mac's Draw tool and stroke eraser in one PDF view: the pointer's places while dragging, the
 *              stroke under way drawn over the page, the strokes written to and removed from the page's ink, and the
 *              page shapes the eraser removes with them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import PencilKit
import GraphiteApple

/// The Draw tool and the stroke eraser of the Mac's markup row in one PDF view. A stroke
/// is drawn over the page while the mouse is down and written to the page's ink when it
/// is let go, one step of the history; the eraser removes each stroke it passes over and
/// records the whole pass as one step. A page shape whose outline the
/// eraser passes over is hidden at once and removed in that step (`PDFShapeEraserPass`).
@MainActor
final class MacPDFPointerInkTool {
    private weak var session: PDFSession?
    private weak var view: PDFView?
    private weak var surface: NSView?
    /// The stroke under way: its page, its style, and the pointer's places on the page.
    private var strokeUnderWay: (page: PDFPage, style: PDFMarkupInkStyle, samples: [PDFPointerInkSample])?
    /// The eraser's pass under way: its page, the page's drawing when the pass began, and
    /// the pointer's last place in the page's drawing space.
    private var erasing: (page: PDFPage, drawingBefore: PKDrawing, lastDrawingPoint: CGPoint?)?
    /// The shapes the pass under way may take, on the page they were read from, and the pointer's last place there; nil
    /// for a protected PDF, and while another device's version of the PDF waits for the ink.
    private var erasingShapes: (page: PDFPage, pass: PDFShapeEraserPass, lastPagePoint: CGPoint?)?
    /// The last page's ink as this tool left it, so a stroke reads the page's record again
    /// only after the page changed otherwise (`PDFSession.pointerInk(on:cached:)`).
    private var lastPageInk: (page: PDFPage, ink: PDFPointerPageInk)?

    init(session: PDFSession, view: PDFView, surface: NSView) {
        self.session = session
        self.view = view
        self.surface = surface
    }

    // MARK: Drawing

    func beginStroke(at viewPoint: CGPoint, timeSeconds: TimeInterval, style: PDFMarkupInkStyle) {
        guard let view, let page = view.page(for: viewPoint, nearest: false) else { return }
        strokeUnderWay = (page, style, [PDFPointerInkSample(pagePoint: view.convert(viewPoint, to: page), timeSeconds: timeSeconds)])
        surface?.needsDisplay = true
    }

    func continueStroke(to viewPoint: CGPoint, timeSeconds: TimeInterval) {
        guard let view, var stroke = strokeUnderWay else { return }
        // Another device's version of the page may have taken its place since the press: the stroke goes on there.
        stroke.page = session?.pageNow(for: stroke.page) ?? stroke.page
        stroke.samples.append(PDFPointerInkSample(pagePoint: view.convert(viewPoint, to: stroke.page), timeSeconds: timeSeconds))
        strokeUnderWay = stroke
        surface?.needsDisplay = true
    }

    /// - Parameter creationDate: The stroke's date, as PencilKit keeps one per stroke; it tells
    ///   two strokes of the same points apart (`PDFStrokeFingerprint`).
    func endStroke(at viewPoint: CGPoint, timeSeconds: TimeInterval, creationDate: Date) {
        continueStroke(to: viewPoint, timeSeconds: timeSeconds)
        guard let session, let stroke = strokeUnderWay else { return }
        strokeUnderWay = nil
        surface?.needsDisplay = true
        do {
            let coordinates = try PDFPointerInk.coordinates(of: stroke.page.bounds(for: .cropBox))
            guard let pencilStroke = PDFPointerInk.stroke(through: stroke.samples, style: stroke.style, coordinates: coordinates,
                                                          creationDate: creationDate) else { return }
            let ink = try session.pointerInk(on: stroke.page, cached: cachedInk(on: stroke.page))
            lastPageInk = (stroke.page, try session.addPointerStroke(pencilStroke, on: stroke.page, to: ink))
        } catch {
            session.reportFailedChange(error)
        }
    }

    /// Drops the stroke under way, as when another tool is chosen while the mouse is down. What the eraser's pass took
    /// is off the page already, so the pass ends as one step of the history.
    func cancelStroke() {
        strokeUnderWay = nil
        endErasing()
        surface?.needsDisplay = true
    }

    private func cachedInk(on page: PDFPage) -> PDFPointerPageInk? {
        guard let lastPageInk, lastPageInk.page === page else { return nil }
        return lastPageInk.ink
    }

    // MARK: Erasing

    func beginErasing(at viewPoint: CGPoint) {
        endErasing() // A pass whose mouse button came up unseen is a step of its own.
        guard let session, let view, let page = view.page(for: viewPoint, nearest: false) else { return }
        do {
            let ink = try session.pointerInk(on: page, cached: cachedInk(on: page))
            lastPageInk = (page, ink)
            erasing = (page, ink.drawing, nil)
            erasingShapes = shapesToErase(on: page, after: nil)
            // Undo chosen with the mouse still down takes back what the pass erased so far, before any earlier step.
            session.registerUnrecordedInkRecorder(for: self) { [weak self] in self?.recordErasedStrokes() }
            erase(at: viewPoint)
        } catch {
            session.reportFailedChange(error)
        }
    }

    func continueErasing(at viewPoint: CGPoint) {
        guard erasing != nil else { return }
        erase(at: viewPoint)
    }

    /// Records the pass as one step of the history.
    func endErasing() {
        guard let session, erasing != nil else { return }
        recordErasedStrokes()
        erasing = nil
        erasingShapes = nil
        session.unregisterPendingInkRecordWriter(for: self)
    }

    /// Records what the pass erased since it began, or since it was last recorded, as a step of its own.
    private func recordErasedStrokes() {
        guard let session, let erasing, erasing.page.document === session.document else { return }
        var recordedInk = false
        if let ink = cachedInk(on: erasing.page) {
            recordedInk = session.registerPointerInkStep(from: erasing.drawingBefore, to: ink.drawing, on: erasing.page)
            self.erasing?.drawingBefore = ink.drawing
        }
        removeTouchedShapes(sharingAStepWithInk: recordedInk)
    }

    // MARK: Shapes under the eraser

    private func shapesToErase(on page: PDFPage, after lastPagePoint: CGPoint?) -> (page: PDFPage, pass: PDFShapeEraserPass, lastPagePoint: CGPoint?)? {
        guard let session, !session.isProtected, session.versionWaitingForInk.version == nil else { return nil }
        return (page, PDFShapeEraserPass(page: page) { annotation in annotation.shouldDisplay }, lastPagePoint)
    }

    /// Hides the shapes on the pointer's way from its last place to this one; they are removed when the pass is recorded.
    private func eraseShapes(at pagePoint: CGPoint) {
        guard var shapes = erasingShapes else { return }
        let start = shapes.lastPagePoint ?? pagePoint
        let reach = PDFPointerInk.eraserReachPoints
        let stepCount = max(1, Int((hypot(pagePoint.x - start.x, pagePoint.y - start.y) / reach).rounded(.up)))
        var newlyTouched: [PDFAnnotation] = []
        for step in 0...stepCount {
            let fraction = CGFloat(step) / CGFloat(stepCount)
            let point = CGPoint(x: start.x + (pagePoint.x - start.x) * fraction, y: start.y + (pagePoint.y - start.y) * fraction)
            newlyTouched += shapes.pass.touch(at: point, reach: reach)
        }
        shapes.lastPagePoint = pagePoint
        erasingShapes = shapes
        guard !newlyTouched.isEmpty else { return }
        for annotation in newlyTouched { annotation.shouldDisplay = false }
        view?.annotationsChanged(on: shapes.page)
    }

    /// Removes the shapes the pass has touched, in the turn of the run loop its strokes are recorded in, which the history
    /// makes one step of both.
    private func removeTouchedShapes(sharingAStepWithInk: Bool) {
        guard let session, let shapes = erasingShapes, !shapes.pass.touched.isEmpty else { return }
        let touched = shapes.pass.touched
        for annotation in touched { annotation.shouldDisplay = true }
        defer {
            erasingShapes = shapesToErase(on: shapes.page, after: shapes.lastPagePoint)
            view?.annotationsChanged(on: shapes.page)
        }
        guard session.versionWaitingForInk.version == nil else { return }
        do {
            for annotation in touched {
                try session.changeShape(annotation, on: shapes.page, to: nil, actionName: touched.count == 1 ? "Delete Shape" : "Delete Shapes")
            }
            if sharingAStepWithInk { session.undoManager.setActionName("Erase") }
        } catch {
            session.reportFailedChange(error)
        }
    }

    private func erase(at viewPoint: CGPoint) {
        guard let session, let view, var erasing, let page = session.pageNow(for: erasing.page) else { return }
        do {
            let erasedInk = cachedInk(on: page)
            let ink = try session.pointerInk(on: page, cached: erasedInk)
            if ink.pageEditCount != erasedInk?.pageEditCount {
                // An undo, or another device's version of the page, changed the ink meanwhile: the pass goes on from there.
                // What it erased before a change that was no step of the ink, as a turned page, is recorded first.
                recordErasedStrokes()
                lastPageInk = (page, ink)
                erasing = (page, ink.drawing, erasing.lastDrawingPoint)
                self.erasing = erasing
                // The shapes too are read again from the page as it is now.
                erasingShapes = shapesToErase(on: page, after: nil)
            }
            let coordinates = try PDFPointerInk.coordinates(of: page.bounds(for: .cropBox))
            let pagePoint = view.convert(viewPoint, to: page)
            eraseShapes(at: pagePoint)
            let drawingPoint = coordinates.overlayPoint(fromPDF: pagePoint)
            self.erasing?.lastDrawingPoint = drawingPoint
            let touched = PDFPointerInk.indicesOfStrokes(in: ink.drawing, alongSegmentFrom: erasing.lastDrawingPoint ?? drawingPoint, to: drawingPoint)
            guard !touched.isEmpty else { return }
            lastPageInk = (page, try session.removePointerStrokes(at: touched, on: page, from: ink))
        } catch {
            session.reportFailedChange(error)
        }
    }

    // MARK: The stroke under way

    /// Draws the stroke under way over the page, at its width as the page is shown, until
    /// its ink is written when the mouse is let go.
    func drawStrokeUnderWay(in surface: NSView, of pdfView: PDFView) {
        guard let stroke = strokeUnderWay, let firstSample = stroke.samples.first else { return }
        let path = NSBezierPath()
        path.move(to: surface.convert(pdfView.convert(firstSample.pagePoint, from: stroke.page), from: pdfView))
        for sample in stroke.samples.dropFirst() { path.line(to: surface.convert(pdfView.convert(sample.pagePoint, from: stroke.page), from: pdfView)) }
        if stroke.samples.count == 1 { path.line(to: path.currentPoint) }
        path.lineWidth = max(1, CGFloat(stroke.style.width.points) * pdfView.scaleFactor)
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        let color = stroke.style.color
        NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: 1).setStroke()
        path.stroke()
    }
}
#endif
