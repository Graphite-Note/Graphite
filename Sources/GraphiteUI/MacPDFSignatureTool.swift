/**
 * File: MacPDFSignatureTool.swift
 * -------------------------------
 * Layer: UI
 * Description: The Mac's Sign tool in one PDF view: places a signature from the row's Sign menu as ink on the page in
 *              view, and moves, resizes by its corners and deletes a placed signature, each one step of the history.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import PencilKit
import GraphiteCore
import GraphiteApple

/// The Sign tool of the Mac's markup row in one PDF view. A placed signature is the page's
/// ink (`PDFSignatureInk`); while the tool is chosen, a press on ink selects the strokes
/// placed with it, which a drag moves, a corner resizes and Delete removes.
@MainActor
final class MacPDFSignatureTool: NSObject {
    private weak var session: PDFSession?
    private weak var pdfView: PDFView?
    private weak var surface: NSView?
    /// The selected placement: its page, the date its strokes share, and their frame in the
    /// page's drawing space, read again after each change of the page.
    private var selection: (page: PDFPage, creationDate: Date, frame: CGRect)?
    /// The drag under way: the corner taken, or nil for a move, where it began in the
    /// drawing space, and the frame it puts the signature in.
    private var drag: (corner: PDFSignatureCorner?, start: CGPoint, frame: CGRect)?
    private var pressMovement = MacPDFPressMovement(start: .zero)
    /// The wall clock, for the date the strokes of a new placement share.
    private let currentDate: () -> Date
    /// The device's signatures, the newest of which Return places; nil where none can be kept.
    var savedSignatures: PDFSignatureStore?
    /// The pane's markup row, whose sheet draws the first signature.
    weak var toolbar: PDFMarkupToolbar?
    /// The dates of the signatures placed since the PDF was opened: one of a single stroke looks as handwriting does.
    private var placedDates: [Date] = []
    /// The arrow keys' moves of the selected signature under way: the page's drawing and the signature's frame before the
    /// first of them, which each is made from, so that many small moves add no rounding; and the ink as the last left it.
    private var arrowMoves: (run: PDFHistoryStepRun, drawingBefore: PKDrawing, frameBefore: CGRect, ink: PDFPointerPageInk)?
    /// Whether an arrow key's move is being written, which knows the signature's new place without reading the ink again.
    private var isWritingArrowMove = false

    /// How near a corner a press must be to take it, and how near ink to select it, in points of the screen.
    private static let reachPoints: CGFloat = 6
    private static let handleSidePoints: CGFloat = 7

    init(session: PDFSession, view: PDFView, surface: NSView, currentDate: @escaping () -> Date) {
        self.session = session
        self.pdfView = view
        self.surface = surface
        self.currentDate = currentDate
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(historyDidStep), name: .NSUndoManagerDidUndoChange, object: session.undoManager)
        center.addObserver(self, selector: #selector(historyDidStep), name: .NSUndoManagerDidRedoChange, object: session.undoManager)
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
    }

    func toolWasPutDown() {
        selection = nil
        drag = nil
        arrowMoves = nil
    }

    /// The frame of the selected signature in the page's drawing space, for tests and the overlay.
    var selectedFrame: CGRect? { selection?.frame }

    // MARK: Placing

    /// Places a signature in the middle of the PDF view's page in view, as one step named
    /// "Add Signature", and selects it.
    func place(_ signature: PDFSavedSignature) {
        guard let session, let pdfView else { return }
        let viewMiddle = CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.midY)
        guard let page = pdfView.page(for: viewMiddle, nearest: true) else { return }
        do {
            let coordinates = try PDFPointerInk.coordinates(of: page.bounds(for: .cropBox))
            let center = coordinates.overlayPoint(fromPDF: pdfView.convert(viewMiddle, to: page))
            // Upright as the page is shown, as a picture and a text box are.
            let drawing = PDFSignatureInk.turned(signature.drawing, forPageQuarterTurns: page.rotation / 90)
            let frame = PDFSignatureInk.placedFrame(forSignatureOf: drawing.bounds.size, centeredAt: center, pageSize: coordinates.overlaySize,
                                                    isSideways: page.rotation / 90 % 2 != 0)
            guard !frame.isNull else { return }
            let creationDate = currentDate()
            let ink = try session.pointerInk(on: page, cached: nil)
            let strokes = PDFSignatureInk.strokes(of: drawing, filling: frame, creationDate: creationDate)
            _ = try session.replacePointerInk(ink, with: PKDrawing(strokes: ink.drawing.strokes + strokes), on: page, actionName: "Add Signature")
            placedDates.append(creationDate)
            select(on: page, creationDate: creationDate)
        } catch {
            session.reportFailedChange(error)
        }
    }

    // MARK: Pointer

    func cursor(atViewPoint viewPoint: CGPoint) -> NSCursor {
        if corner(at: viewPoint) != nil { return .crosshair }
        if let selection, let point = drawingPoint(viewPoint, on: selection.page), selection.frame.contains(point) { return .openHand }
        return .arrow
    }

    func mouseDown(at viewPoint: CGPoint) {
        drag = nil
        pressMovement = MacPDFPressMovement(start: viewPoint)
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: false), let point = drawingPoint(viewPoint, on: page) else { return }
        // The other side of a split may have moved it.
        readSelectionAgain()
        if let selection, selection.page === page {
            if let corner = corner(at: viewPoint) {
                drag = (corner, point, selection.frame)
            } else if selection.frame.contains(point) {
                drag = (nil, point, selection.frame)
            }
        }
        if drag == nil {
            selection = nil
            if let creationDate = creationDateOfInk(at: point, on: page) {
                select(on: page, creationDate: creationDate)
                if let frame = selection?.frame { drag = (nil, point, frame) }
            }
        }
        surface?.needsDisplay = true
    }

    func mouseDragged(to viewPoint: CGPoint) {
        guard let selection, let drag, pressMovement.isDrag(at: viewPoint), let point = drawingPoint(viewPoint, on: selection.page) else { return }
        let frame: CGRect = if let corner = drag.corner {
            PDFSignatureInk.resized(selection.frame, draggingCorner: corner, to: point)
        } else {
            // With its middle kept on the page: past the edge it would be neither drawn nor there to click.
            Self.moved(selection.frame, by: CGVector(dx: point.x - drag.start.x, dy: point.y - drag.start.y),
                       keepingMiddleOnPageOf: coordinates(of: selection.page)?.overlaySize)
        }
        self.drag = (drag.corner, drag.start, frame)
        surface?.needsDisplay = true
    }

    func mouseUp(at viewPoint: CGPoint) {
        mouseDragged(to: viewPoint)
        guard let drag, let selection else { return }
        self.drag = nil
        surface?.needsDisplay = true
        guard drag.frame != selection.frame else { return }
        changeSelection(to: drag.frame, actionName: drag.corner == nil ? "Move Signature" : "Resize Signature")
    }

    // MARK: Keys and menu

    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard selection != nil, let key = event.charactersIgnoringModifiers?.unicodeScalars.first else { return false }
        switch Int(key.value) {
        case NSBackspaceCharacter, NSDeleteCharacter, NSDeleteFunctionKey: deleteSelection()
        case Self.escapeCharacter: selection = nil
        default: return false
        }
        surface?.needsDisplay = true
        return true
    }

    private static let escapeCharacter = 0x1B

    func menu(atViewPoint viewPoint: CGPoint) -> NSMenu? {
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: false), let point = drawingPoint(viewPoint, on: page) else { return nil }
        readSelectionAgain()
        if selection?.page !== page || selection?.frame.contains(point) != true {
            guard let creationDate = creationDateOfInk(at: point, on: page) else { return nil }
            select(on: page, creationDate: creationDate)
        }
        surface?.needsDisplay = true
        let menu = NSMenu()
        menu.addItem(MacPDFPageToolMenuItem(title: "Delete") { [weak self] in self?.deleteSelection() })
        return menu
    }

    func deleteSelection() {
        guard selection != nil else { return }
        changeSelection(to: nil, actionName: "Delete Signature")
        selection = nil
        surface?.needsDisplay = true
    }

    // MARK: Ink

    private func changeSelection(to newFrame: CGRect?, actionName: String) {
        guard let session, let selection, let page = session.pageNow(for: selection.page) else { return }
        do {
            let ink = try session.pointerInk(on: page, cached: nil)
            guard let frame = PDFSignatureInk.frame(ofStrokesCreatedAt: selection.creationDate, in: ink.drawing) else {
                self.selection = nil
                return
            }
            let drawing = PDFSignatureInk.drawing(ink.drawing, movingStrokesCreatedAt: selection.creationDate, from: frame, to: newFrame)
            _ = try session.replacePointerInk(ink, with: drawing, on: page, actionName: actionName)
            if newFrame != nil { select(on: page, creationDate: selection.creationDate) }
        } catch {
            session.reportFailedChange(error)
        }
    }

    private func select(on page: PDFPage, creationDate: Date) {
        guard let ink = pageInk(on: page),
              let frame = PDFSignatureInk.frame(ofStrokesCreatedAt: creationDate, in: ink.drawing) else {
            selection = nil
            return
        }
        selection = (page, creationDate, frame)
    }

    /// The date of the topmost stroke at a point of the page's drawing space, which its placement's strokes share; nil on an
    /// imported notebook's handwriting, whose whole page shared one date until December 2026 and was taken for one signature.
    private func creationDateOfInk(at point: CGPoint, on page: PDFPage) -> Date? {
        guard let pdfView, let ink = pageInk(on: page) else { return nil }
        let reach = Self.reachPoints / max(pdfView.scaleFactor, 0.01)
        guard let index = PDFPointerInk.indicesOfStrokes(in: ink.drawing, touching: point, reach: reach).first else { return nil }
        let strokes = ink.drawing.strokes // Read once: PencilKit makes the whole list again at each read.
        let creationDate = strokes[index].path.creationDate
        let placement = PDFSignatureInk.indicesOfStrokes(createdAt: creationDate, in: ink.drawing).map { strokeIndex in strokes[strokeIndex] }
        return ImportedInkRecognition.areImported(placement) ? nil : creationDate
    }

    /// The page's ink, or nil when its record cannot be read: then no placement is on it to select.
    private func pageInk(on page: PDFPage) -> PDFPointerPageInk? {
        try? session?.pointerInk(on: page, cached: nil) // Unreadable ink has no placement to select.
    }

    private func coordinates(of page: PDFPage) -> PageCoordinates? {
        try? PDFPointerInk.coordinates(of: page.bounds(for: .cropBox)) // A page with no size has no point.
    }

    /// A frame moved in the page's drawing space, whose origin is the page's corner; a page with no size sets no limit. A
    /// frame whose middle is past the edge already does not jump back; it only goes no further.
    private static func moved(_ frame: CGRect, by delta: CGVector, keepingMiddleOnPageOf pageSize: CGSize?) -> CGRect {
        let moved = frame.offsetBy(dx: delta.dx, dy: delta.dy)
        guard let pageSize else { return moved }
        let middle = CGRect(x: frame.midX, y: frame.midY, width: 0, height: 0)
        return PDFSession.keepingCenter(of: moved, inside: CGRect(origin: .zero, size: pageSize).union(middle))
    }

    private func drawingPoint(_ viewPoint: CGPoint, on page: PDFPage) -> CGPoint? {
        guard let pdfView, let coordinates = coordinates(of: page) else { return nil }
        return coordinates.overlayPoint(fromPDF: pdfView.convert(viewPoint, to: page))
    }

    private func viewPoint(_ drawingPoint: CGPoint, on page: PDFPage) -> CGPoint? {
        guard let pdfView, let coordinates = coordinates(of: page) else { return nil }
        return pdfView.convert(coordinates.pdfPoint(fromOverlay: drawingPoint), from: page)
    }

    private func corner(at viewPoint: CGPoint) -> PDFSignatureCorner? {
        guard let selection else { return nil }
        return PDFSignatureCorner.allCases.first { corner in
            guard let center = self.viewPoint(corner.point(of: selection.frame), on: selection.page) else { return false }
            return hypot(viewPoint.x - center.x, viewPoint.y - center.y) <= Self.reachPoints
        }
    }

    @objc private func historyDidStep() {
        guard selection != nil else { return }
        readSelectionAgain()
        surface?.needsDisplay = true
    }

    /// The page may have been replaced by another device's version of it (`PDFSession.takePagesChanged`): a change made to
    /// the page as it was would write its former ink over what the other device wrote.
    func pagesDidChange() { if !isWritingArrowMove { historyDidStep() } }

    /// Finds the selected signature where its page has it now; nothing is selected once it is gone.
    private func readSelectionAgain() {
        guard let selection else { return }
        guard let page = session?.pageNow(for: selection.page) else {
            self.selection = nil
            return
        }
        select(on: page, creationDate: selection.creationDate)
    }

    // MARK: The selection's frame

    /// Draws the selected signature's frame, where a drag puts it, with a handle at each corner.
    func drawSelectionFrame(in surface: NSView, of pdfView: PDFView) {
        guard let selection else { return }
        let frame = drag?.frame ?? selection.frame
        let corners = [PDFSignatureCorner.topLeft, .topRight, .bottomRight, .bottomLeft].compactMap { corner in
            viewPoint(corner.point(of: frame), on: selection.page).map { point in surface.convert(point, from: pdfView) }
        }
        guard corners.count == 4 else { return }
        let outline = NSBezierPath()
        outline.move(to: corners[0])
        for corner in corners.dropFirst() { outline.line(to: corner) }
        outline.close()
        outline.lineWidth = 1
        outline.setLineDash([4, 3], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        outline.stroke()
        for center in corners {
            let side = Self.handleSidePoints
            let handle = NSBezierPath(ovalIn: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
            NSColor.white.setFill()
            handle.fill()
            NSColor.controlAccentColor.setStroke()
            handle.stroke()
        }
    }
}

extension MacPDFSignatureTool: MacPDFObjectTool {
    /// The dates known to be signatures' without looking at their strokes: those placed here, and the selected one's.
    var knownDates: [Date] { placedDates + (selection.map { selected in [selected.creationDate] } ?? []) }

    var chosenObject: MacPDFPageObject? {
        guard let selection, let coordinates = coordinates(of: selection.page) else { return nil }
        return MacPDFPageObject(signatureCreatedAt: selection.creationDate, bounds: PDFSignatureInk.pageRectangle(of: selection.frame, in: coordinates),
                                page: selection.page)
    }

    func choose(_ object: MacPDFPageObject) {
        switch object.reference {
        case .ink(let creationDate): select(on: object.page, creationDate: creationDate)
        case .annotation: return
        }
    }

    func letGoOfChosenObject() { selection = nil }

    func moveChosenObject(by delta: CGVector, joining run: PDFHistoryStepRun) {
        guard let session, let selection, let page = session.pageNow(for: selection.page), let coordinates = coordinates(of: page) else { return }
        do {
            let ink = try session.pointerInk(on: page, cached: arrowMoves?.run === run ? arrowMoves?.ink : nil)
            let before: (drawing: PKDrawing, frame: CGRect)
            if let arrowMoves, arrowMoves.run === run {
                before = (arrowMoves.drawingBefore, arrowMoves.frameBefore)
            } else {
                guard let frame = PDFSignatureInk.frame(ofStrokesCreatedAt: selection.creationDate, in: ink.drawing) else { return self.selection = nil }
                before = (ink.drawing, frame)
            }
            let origin = coordinates.pdfPoint(fromOverlay: selection.frame.origin)
            let target = coordinates.overlayPoint(fromPDF: CGPoint(x: origin.x + delta.dx, y: origin.y + delta.dy))
            let frame = Self.moved(selection.frame, by: CGVector(dx: target.x - selection.frame.minX, dy: target.y - selection.frame.minY),
                                   keepingMiddleOnPageOf: coordinates.overlaySize)
            guard PDFObjectArrow.isMove(from: selection.frame.origin, to: frame.origin) else { return }
            let drawing = PDFSignatureInk.drawing(before.drawing, movingStrokesCreatedAt: selection.creationDate, from: before.frame, to: frame)
            isWritingArrowMove = true
            defer { isWritingArrowMove = false }
            let moved = try session.replacePointerInk(ink, with: drawing, on: page, actionName: "Move Signature", joining: run)
            arrowMoves = (run, before.drawing, before.frame, moved)
            self.selection = (page, selection.creationDate, frame)
        } catch {
            session.reportFailedChange(error)
        }
    }

    func deleteChosenObject() { deleteSelection() }

    /// Places the signature drawn last; with none kept, opens the row's sheet to draw one, which then places it.
    func placeObjectInMiddleOfPage() {
        savedSignatures?.loadIfNeeded()
        if let signature = savedSignatures?.signatures.last { place(signature) } else { toolbar?.isCreatingSignature = true }
    }
}
#endif
