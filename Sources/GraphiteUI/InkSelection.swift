/**
 * File: InkSelection.swift
 * ------------------------
 * Layer: UI
 * Description: Graphite's lasso on a canvas (`InkSelectionController`) and the palette's switch for
 *              Graphite's own tools; the lasso's geometry and rules are `InkLasso`, its selection's
 *              floating toolbar `LassoSelectionToolbar`.
 *
 * Authors: Bahey Shalash
 * Version: 0.26
 * Date: 31/12/2026
 */
import Foundation
import Observation

/// Graphite's own tools that the canvases following the floating palette take instead of
/// drawing: its lasso, its laser pointer, the text tool and tape. The palette's
/// own lasso is PencilKit's, which can neither resize nor recolor what it selects and tells
/// nobody what that is. Each is switched on from the palette's accessory menu and off again
/// by choosing any tool; only one is on at a time, as one value holds which. They are not
/// kept between launches.
///
/// Each window has its own (`PaletteInkSelection.of(_:)` on the iPad; owner, 2026-10-21):
/// the lasso taken up in one window leaves the pen of another window drawing.
@MainActor @Observable
final class PaletteInkSelection {
    /// The tool of Graphite's the palette's canvases use, or none, while they draw.
    enum Tool: Equatable {
        case none, lasso, laser, textBox, tape
    }

    /// Posted with the selection that changed as its object.
    static let didChange = Notification.Name("GraphitePaletteInkSelectionDidChange")
    var tool = Tool.none {
        didSet { if tool != oldValue { NotificationCenter.default.post(name: Self.didChange, object: self) } }
    }

    /// Graphite's lasso ("Select Ink").
    var isOn: Bool {
        get { tool == .lasso }
        set { take(.lasso, isOn: newValue) }
    }
    /// The laser pointer.
    var pointsWithLaser: Bool {
        get { tool == .laser }
        set { take(.laser, isOn: newValue) }
    }
    /// The text tool, on PDF pages.
    var placesTextBoxes: Bool {
        get { tool == .textBox }
        set { take(.textBox, isOn: newValue) }
    }
    /// The Tape tool, on PDF pages.
    var laysTape: Bool {
        get { tool == .tape }
        set { take(.tape, isOn: newValue) }
    }

    /// Takes up a tool, or puts it away when it is the one in use.
    private func take(_ chosen: Tool, isOn: Bool) {
        if isOn { tool = chosen } else if tool == chosen { tool = .none }
    }

    /// A tool chosen in the palette puts Graphite's tools away.
    func endForChosenTool() {
        tool = .none
    }
}

#if canImport(UIKit)
import UIKit
import PencilKit
import PDFKit
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// Graphite's lasso on one canvas. A loop drawn around strokes and pictures, freehand or
/// as a rectangle (`LassoShape`), or a tap on a stroke, selects them; the selection's frame
/// moves and resizes them, and its menu cuts, copies, duplicates, deletes and recolors
/// them, or takes a picture of the area. Every change is one step of the document's
/// history, the ink's and the pictures' together.
///
/// A loop that encloses nothing selectable still marks an area, shown tinted, whose menu
/// takes a picture of it: of the page or the drawing with its pictures and ink, at print
/// resolution (`LassoAreaCapture`).
///
/// The selection is the positions of its strokes in the canvas's drawing and the names of
/// its pictures. While its frame is dragged, the canvas shows the drawing without them
/// and the frame shows their picture; they move when the drag ends.
@MainActor
final class InkSelectionController: NSObject, UIGestureRecognizerDelegate, @preconcurrency UIEditMenuInteractionDelegate {
    private unowned let canvas: HistoryCanvasView
    private(set) var selectedStrokeIndices: [Int] = []
    /// Where the Lasso panel's switches are read (`LassoSelectionKinds`); tests give their own.
    var preferences: UserDefaults = .standard
    /// The pictures selected with the ink (`LassoCanvasContent`).
    private(set) var selectedPictureIdentifiers: [String] = []
    /// The loop the selection or the area was taken with, in the drawing's coordinates.
    /// A picture of the selection is of this area; nil once the selection has moved, as
    /// for a selection made with a tap.
    private(set) var lassoedLoop: [CGPoint]?
    /// True while an area is marked that holds nothing selectable.
    private(set) var isShowingLassoedArea = false
    /// Only one canvas has a selection at a time, as only one page is written on at a time.
    private static weak var controllerWithSelection: InkSelectionController?

    private lazy var loopRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handleLoop(_:)))
    private lazy var tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    /// A tap of what does not draw here: a finger, while only the Pencil draws.
    private lazy var tapBesideRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTapBeside(_:)))
    private lazy var selectionTapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleSelectionTap(_:)))
    /// The floating toolbar beside the selection (`LassoSelectionToolbar`), in place of an edit
    /// menu, to which iOS adds Ask Siri.
    private(set) lazy var selectionToolbar = LassoSelectionToolbar(canvas: canvas,
                                                                   frameView: { [weak self] in self?.selectionView }) { [weak self] width in
        self?.selectionToolbarCommands(availableWidth: width) ?? LassoToolbarCommands(items: [], moreMenuElements: [])
    }
    /// The menu of a tap beside the ink (Paste) and of a marked area.
    private lazy var canvasMenu = UIEditMenuInteraction(delegate: self)
    /// The loop's line, over a wider white halo, around a faint tint of the area.
    private let loopLayer = CAShapeLayer()
    private let loopHaloLayer = CAShapeLayer()
    /// The loop being drawn or shown, in the drawing's coordinates. Each point is taken into
    /// them as it arrives, at the canvas's zoom and offset of that moment: a PDF page's canvas
    /// is laid out again when a zoom settles or when the part of the page it covers moves
    /// (`PDFCanvasShownRegion`), and points kept in the canvas's own coordinates from before
    /// that would have been read at the new zoom, and the loop would have enclosed elsewhere.
    private var loopInDrawing: [CGPoint] = []
    /// Where a rectangular lasso began, in the drawing's coordinates.
    private var rectangleStart: CGPoint?
    private var selectionView: SelectionFrameView?
    /// The drawing, the pictures and the frame when a drag of the selection began.
    private var dragStart: (drawing: PKDrawing, pictures: [LassoPicture], frame: CGRect)?
    private var pastePoint: CGPoint = .zero
    /// The scale the frame and the loop were last drawn at, to redraw them after a zoom.
    private var shownScreenScale: CGFloat = 0
    /// The canvas's zoom the loop was last drawn at, to place it again after a zoom.
    private var shownLoopZoomScale: CGFloat = 0
    /// Listens to the zoom of the PDF view holding the canvas, while the lasso is on.
    private var zoomObservation: NotificationObservation?
    var isObservingZoom: Bool { zoomObservation != nil }

    /// The frame reaches this far beyond the ink, so its handles are clear of it.
    private static let frameMargin: CGFloat = 8
    private static let duplicateOffset = CGSize(width: 16, height: 16)
    /// A smoothed stroke's date is this many seconds after the date of the stroke it was (`smoothSelection`).
    private static let smoothedStrokeDelay = 0.001
    /// The most pixels along one side of the picture shown while a selection is dragged.
    private static let maximumPreviewSideInPixels: CGFloat = 4_096
    /// The loop's line and dashes, in screen points, at any zoom.
    private static let loopLineWidth: CGFloat = 1.5
    private static let increasedContrastLoopLineWidth: CGFloat = 2.5
    private static let loopDashPattern: [CGFloat] = [6, 4]
    private static let loopHaloWidth: CGFloat = 1

    init(canvas: HistoryCanvasView) {
        self.canvas = canvas
        super.init()
        loopLayer.zPosition = 2
        loopHaloLayer.zPosition = 1
        loopLayer.lineJoin = .round
        loopHaloLayer.lineJoin = .round
    }

    /// Whether the canvas selects instead of drawing. Switching it off ends the selection.
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive {
                installRecognizers()
                observeZoomOfEnclosingPDFView()
            } else {
                zoomObservation = nil
                clearSelection()
            }
            loopRecognizer.isEnabled = isActive
            tapRecognizer.isEnabled = isActive
            tapBesideRecognizer.isEnabled = isActive
        }
    }

    /// What the canvas offers besides its ink: its pictures, and what lies under the ink.
    var content: LassoCanvasContent? { canvas as? LassoCanvasContent }

    private func installRecognizers() {
        guard loopRecognizer.view == nil else { return }
        loopRecognizer.maximumNumberOfTouches = 1
        loopRecognizer.delegate = self
        tapRecognizer.delegate = self
        tapBesideRecognizer.delegate = self
        canvas.addGestureRecognizer(loopRecognizer)
        canvas.addGestureRecognizer(tapRecognizer)
        canvas.addGestureRecognizer(tapBesideRecognizer)
        canvas.addInteraction(canvasMenu)
    }

    /// A PDF view zooms its pages without laying out their canvases again; the frame's
    /// handles and the loop's line are redrawn to keep their size on screen. Only the PDF view
    /// holding the canvas matters: another PDF's zoom redraws nothing here.
    private func observeZoomOfEnclosingPDFView() {
        guard zoomObservation == nil else { return }
        zoomObservation = NotificationObservation(name: .PDFViewScaleChanged, queue: .main) { [weak self] notification in
            let zoomedViewIdentifier = notification.object.map { zoomedView in ObjectIdentifier(zoomedView as AnyObject) }
            MainActor.assumeIsolated {
                guard let self, self.canvasIsInside(viewIdentifiedBy: zoomedViewIdentifier) else { return }
                self.canvasDidChangeScale()
            }
        }
    }

    private func canvasIsInside(viewIdentifiedBy identifier: ObjectIdentifier?) -> Bool {
        guard let identifier else { return false }
        var ancestor: UIView? = canvas
        while let currentView = ancestor {
            if ObjectIdentifier(currentView) == identifier { return true }
            ancestor = currentView.superview
        }
        return false
    }

    /// The lasso takes the touches the canvas would draw with: the Pencil, and a finger when
    /// fingers draw, but not a hand resting while Apple Pencil writes (`CanvasToolTouches`). A
    /// touch on the selection's frame moves or resizes it and starts no loop.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard !canvas.refusesTools, !CanvasToolTouches.isHandResting(touch) else { return false }
        let drawsHere = canvas.drawingGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: touch.type.rawValue))
        if gestureRecognizer === tapBesideRecognizer {
            guard !drawsHere, Self.controllerWithSelection != nil else { return false }
        } else if !drawsHere {
            return false
        }
        if let selectionView, let touchedView = touch.view, touchedView.isDescendant(of: selectionView) { return false }
        // A touch on the selection's bar is the bar's: it neither ends the selection nor starts a loop.
        if FloatingSelectionToolbar.contains(touch.view) { return false }
        if gestureRecognizer === loopRecognizer {
            let point = drawingPoint(fromCanvas: touch.location(in: canvas))
            // The marked area is dragged out of the PDF (`PDFLiveViewDrag`); a loop there would end it.
            if isOnDraggableArea(point) { return false }
            touchDownLocation = point
        }
        return true
    }

    /// Whether a point of the drawing is in a marked area that a drag carries to a note.
    private func isOnDraggableArea(_ point: CGPoint) -> Bool {
        guard isShowingLassoedArea, let captureRegion, captureRegion.contains(point) else { return false }
        return content?.lassoLiveViewElement(of: captureRegion) != nil
    }

    /// Where the touch the loop recognizer was given came down, in the drawing's coordinates.
    private var touchDownLocation: CGPoint?

    // MARK: Coordinates

    /// How large a point of the canvas is on screen: a PDF page's canvas is scaled with its page.
    private var screenPointsPerCanvasPoint: CGFloat {
        max(canvas.convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: nil).width, 0.01)
    }

    private var zoomScale: CGFloat { max(canvas.zoomScale, 0.0001) }

    /// How near a tap must be to what it selects, in the drawing's points.
    var tapReachInDrawing: CGFloat { InkLasso.tapReach / screenPointsPerCanvasPoint / zoomScale }

    func drawingPoint(fromCanvas point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / zoomScale, y: point.y / zoomScale)
    }

    private func canvasRectangle(fromDrawing rectangle: CGRect) -> CGRect {
        CGRect(x: rectangle.minX * zoomScale, y: rectangle.minY * zoomScale, width: rectangle.width * zoomScale, height: rectangle.height * zoomScale)
    }

    private func drawingRectangle(fromCanvas rectangle: CGRect) -> CGRect {
        CGRect(x: rectangle.minX / zoomScale, y: rectangle.minY / zoomScale, width: rectangle.width / zoomScale, height: rectangle.height / zoomScale)
    }

    // MARK: Selecting

    @objc private func handleLoop(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: canvas)
        switch recognizer.state {
        case .began:
            // The pan is recognized only after the touch has moved a little, and its
            // translation starts from there; the loop starts where the touch came down. A
            // rectangle began 15 points late, cutting off the corner it was dragged from.
            beginLoop(at: touchDownLocation ?? drawingPoint(fromCanvas: point), reaching: drawingPoint(fromCanvas: point))
            touchDownLocation = nil
        case .changed:
            loopDidMove(to: point)
        case .ended:
            loopDidEnd(at: point)
        default:
            loopWasCancelled()
        }
    }

    /// A loop, or a rectangle, begins where the touch came down, in the canvas's coordinates.
    func loopDidBegin(at start: CGPoint, reaching point: CGPoint) {
        beginLoop(at: drawingPoint(fromCanvas: start), reaching: drawingPoint(fromCanvas: point))
    }

    /// The loop reaches a point of the canvas, in its coordinates as they are now.
    func loopDidMove(to point: CGPoint) {
        extendLoop(to: drawingPoint(fromCanvas: point))
    }

    /// Takes what the loop encloses, closed from where the hand lifted back to where it came
    /// down, or marks its area; either way the loop then shows closed.
    func loopDidEnd(at point: CGPoint) {
        extendLoop(to: drawingPoint(fromCanvas: point))
        let drawingLoop = loopInDrawing
        let isRectangle = rectangleStart != nil
        rectangleStart = nil
        removeLoop()
        guard isLargeEnough(drawingLoop, isRectangle: isRectangle) else { return }
        selectContents(enclosedByDrawingLoop: drawingLoop)
    }

    private func beginLoop(at start: CGPoint, reaching point: CGPoint) {
        clearSelection()
        if LassoShape.stored == .rectangle {
            rectangleStart = start
            loopInDrawing = InkLasso.rectangleLoop(from: start, to: point)
        } else {
            rectangleStart = nil
            loopInDrawing = [start, point]
        }
        showLoop(.beingDrawn)
    }

    private func extendLoop(to point: CGPoint) {
        if let rectangleStart { loopInDrawing = InkLasso.rectangleLoop(from: rectangleStart, to: point) } else { loopInDrawing.append(point) }
        showLoop(.beingDrawn)
    }

    func loopWasCancelled() {
        rectangleStart = nil
        removeLoop()
    }

    /// The loop's line and its halo while they are shown, for checking how they are drawn.
    var shownLoopLayers: (line: CAShapeLayer, halo: CAShapeLayer)? {
        loopLayer.superlayer == nil ? nil : (loopLayer, loopHaloLayer)
    }

    /// A loop too short or enclosing too little on screen once closed, or a box thinner than a
    /// tap's reach, is a slip (`InkLasso`'s rules). The loop is in the drawing's coordinates.
    private func isLargeEnough(_ loop: [CGPoint], isRectangle: Bool) -> Bool {
        let scale = screenPointsPerCanvasPoint * zoomScale
        return isRectangle ? InkLasso.isRectangleLoopLargeEnough(loop, screenPointsPerLoopPoint: scale)
            : InkLasso.isFreehandLoopLargeEnough(loop, screenPointsPerLoopPoint: scale)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        endWaitForSecondTap()
        let point = recognizer.location(in: canvas)
        // A tap on one page ends a selection on another, as a tap beside it does.
        let otherController = Self.controllerWithSelection.flatMap { other in other === self ? nil : other }
        otherController?.clearSelection()
        let hadSelection = !selectedStrokeIndices.isEmpty || !selectedPictureIdentifiers.isEmpty || isShowingLassoedArea || otherController != nil
        // A tap on another stroke or page shape selects it at once; beside them it ends the selection.
        if selectStroke(at: point) || selectShape(at: point) { return }
        if !hadSelection, LassoPasteboard.hasContent {
            pastePoint = point
            canvasMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: MenuIdentifier.paste as NSString, sourcePoint: point))
        }
    }

    /// A finger beside what the lasso took lets go of it, as the Pencil's tap does. While only the Pencil draws, the lasso
    /// is the Pencil's, and such a tap did nothing: the selection stayed until one of its commands was used (issue #403).
    @objc private func handleTapBeside(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        Self.endSelection()
    }

    /// Whether the lasso holds a selection or a marked area on a canvas inside `view`.
    static func hasSelection(inside view: UIView) -> Bool {
        controllerWithSelection?.canvas.isDescendant(of: view) == true
    }

    /// Ends the lasso's selection or marked area, on whichever canvas it is. The tap that does is not the first of two, which
    /// zoomed the page.
    static func endSelection() {
        controllerWithSelection?.endWaitForSecondTap()
        controllerWithSelection?.clearSelection()
    }

    /// Ends the wait for a second tap of the views around the canvas. PDFKit's double tap waits a third of a second for one,
    /// and UIKit gives none of a touch's recognizers another touch until all of them are done: a loop drawn within that time
    /// reached no lasso (HUNT-1222). The lasso has taken this tap, so no double tap is to come of it.
    private func endWaitForSecondTap() {
        var ancestor = canvas.superview
        while let view = ancestor {
            for case let doubleTap as UITapGestureRecognizer in view.gestureRecognizers ?? []
            where doubleTap.numberOfTapsRequired > 1 && doubleTap.isEnabled && doubleTap.state == .possible {
                // UIKit's way to end a recognizer: switched off, it forgets its touches.
                doubleTap.isEnabled = false
                doubleTap.isEnabled = true
            }
            ancestor = view.superview
        }
    }

    /// What the shown loop is: one being drawn, the area a loop marked, or the loop that took
    /// the selection.
    private enum LoopAppearance {
        case beingDrawn, markedArea, aroundSelection
    }

    /// The loop as it is drawn, or once the hand lifts: a dashed line in the accent as it reads
    /// on white over a white halo, the same width and dashes on screen at any zoom. Once lifted
    /// it shows closed, from its last point back to its first, as it selected; around a faint
    /// tint when it marked an area, as while a rectangle is dragged.
    private func showLoop(_ appearance: LoopAppearance) {
        let loopPoints = loopInDrawing.map { point in CGPoint(x: point.x * zoomScale, y: point.y * zoomScale) }
        guard let firstPoint = loopPoints.first else { return }
        let path = CGMutablePath()
        path.move(to: firstPoint)
        for point in loopPoints.dropFirst() { path.addLine(to: point) }
        let isRectangleBeingDragged = appearance == .beingDrawn && rectangleStart != nil
        if appearance != .beingDrawn || isRectangleBeingDragged { path.closeSubpath() }
        let isTinted = appearance == .markedArea || isRectangleBeingDragged
        let canvasPointsPerScreenPoint = 1 / screenPointsPerCanvasPoint
        let lineColor = LassoColors.line(for: canvas.traitCollection)
        let lineWidth = canvas.traitCollection.accessibilityContrast == .high ? Self.increasedContrastLoopLineWidth : Self.loopLineWidth
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        loopLayer.path = path
        loopLayer.strokeColor = lineColor.cgColor
        loopLayer.fillColor = isTinted ? lineColor.withAlphaComponent(LassoColors.areaFillOpacity).cgColor : nil
        loopLayer.lineWidth = lineWidth * canvasPointsPerScreenPoint
        loopLayer.lineDashPattern = Self.loopDashPattern.map { length in NSNumber(value: Double(length * canvasPointsPerScreenPoint)) }
        loopHaloLayer.path = path
        loopHaloLayer.fillColor = nil
        loopHaloLayer.strokeColor = LassoColors.halo.cgColor
        loopHaloLayer.lineWidth = (lineWidth + 2 * Self.loopHaloWidth) * canvasPointsPerScreenPoint
        if loopHaloLayer.superlayer !== canvas.layer { canvas.layer.addSublayer(loopHaloLayer) }
        if loopLayer.superlayer !== canvas.layer { canvas.layer.addSublayer(loopLayer) }
        CATransaction.commit()
        shownScreenScale = screenPointsPerCanvasPoint
        shownLoopZoomScale = zoomScale
    }

    private func removeLoop() {
        loopInDrawing = []
        loopLayer.removeFromSuperlayer()
        loopHaloLayer.removeFromSuperlayer()
    }

    /// Selects the strokes and pictures enough of which lies inside a loop given in the
    /// canvas's own coordinates, closed from its last point back to its first (`InkLasso`'s
    /// rules), and shows the loop closed around them. A loop that takes nothing marks its
    /// area, whose menu takes a picture.
    func selectContents(enclosedBy loop: [CGPoint]) {
        selectContents(enclosedByDrawingLoop: loop.map(drawingPoint(fromCanvas:)))
    }

    var includedKinds: LassoSelectionKinds {
        LassoSelectionKinds.stored(in: preferences).effective(among: LassoOptionsPanel.shownKinds(offersTextBoxes: content?.offersTextBoxesToLasso == true))
    }

    /// Selects what a loop in the drawing's coordinates takes, each stroke by where it runs on
    /// the page with its own transform (`InkLasso.takesStroke(_:inLoop:)`).
    private func selectContents(enclosedByDrawingLoop loop: [CGPoint]) {
        let drawingLoop = InkLasso.closed(loop)
        let loopBounds = InkLasso.bounds(of: drawingLoop)
        guard !loopBounds.isNull else { return }
        // Only the kinds switched on in the Lasso panel; a loop around nothing else marks its area.
        let kinds = includedKinds
        let strokeIndices = !kinds.contains(.handwriting) ? [] : canvas.drawing.strokes.enumerated().compactMap { strokeIndex, stroke -> Int? in
            InkLasso.takesStroke(stroke, inLoop: drawingLoop) ? strokeIndex : nil
        }
        let pictureIdentifiers = (content?.lassoPictures() ?? []).compactMap { picture -> String? in
            guard kinds.takesPicture(identifiedAs: picture.identifier), picture.boundingFrame.intersects(loopBounds) else { return nil }
            return InkLasso.takesPicture(framed: picture.frame, turnedBy: picture.rotationRadians, inLoop: drawingLoop) ? picture.identifier : nil
        }
        if strokeIndices.isEmpty, pictureIdentifiers.isEmpty {
            markArea(drawingLoop)
        } else {
            select(strokeIndices, pictures: pictureIdentifiers)
            guard hasSelection else { return }
            lassoedLoop = drawingLoop
            loopInDrawing = drawingLoop
            showLoop(.aroundSelection)
        }
    }

    /// Selects the topmost stroke whose ink passes near a point of the canvas, measured on the
    /// page with the stroke's own transform (`InkLasso.stroke(_:passesWithin:of:)`); false when
    /// there is none or the Lasso panel has Handwriting off, and the selection then ends.
    @discardableResult
    func selectStroke(at point: CGPoint) -> Bool {
        guard includedKinds.contains(.handwriting) else {
            select([])
            return false
        }
        let drawingPoint = drawingPoint(fromCanvas: point)
        let reach = tapReachInDrawing
        let touchedIndex = canvas.drawing.strokes.enumerated().reversed().first { _, stroke in
            InkLasso.stroke(stroke, passesWithin: reach, of: drawingPoint)
        }?.offset
        select(touchedIndex.map { index in [index] } ?? [])
        return touchedIndex != nil
    }

    /// Selects the strokes at the positions in the canvas's drawing and the named pictures,
    /// and shows their menu.
    func select(_ strokeIndices: [Int], pictures pictureIdentifiers: [String] = []) {
        removeArea()
        let strokeCount = canvas.drawing.strokes.count
        selectedStrokeIndices = Array(Set(strokeIndices.filter { index in (0..<strokeCount).contains(index) })).sorted()
        let existingPictures = Set((content?.lassoPictures() ?? []).map(\.identifier))
        selectedPictureIdentifiers = pictureIdentifiers.filter(existingPictures.contains)
        forgetLassoedLoop()
        guard hasSelection else { return clearSelection() }
        takeSelectionFromOtherCanvases()
        showSelectionFrame()
        selectionToolbar.present()
    }

    /// Marks an area the lasso enclosed that holds nothing selectable, and offers its menu.
    private func markArea(_ drawingLoop: [CGPoint]) {
        clearSelection()
        takeSelectionFromOtherCanvases()
        lassoedLoop = drawingLoop
        isShowingLassoedArea = true
        loopInDrawing = drawingLoop
        showLoop(.markedArea)
        let bounds = canvasRectangle(fromDrawing: InkLasso.bounds(of: drawingLoop))
        canvasMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: MenuIdentifier.area as NSString, sourcePoint: CGPoint(x: bounds.midX, y: bounds.minY)))
    }

    private func removeArea() {
        guard isShowingLassoedArea else { return }
        isShowingLassoedArea = false
        lassoedLoop = nil
        removeLoop()
    }

    /// The selection is no longer the loop's: it was made otherwise, moved or turned. The loop
    /// shown closed around it goes, and a picture of the selection is of the selection itself.
    private func forgetLassoedLoop() {
        lassoedLoop = nil
        if !isShowingLassoedArea { removeLoop() }
    }

    private func takeSelectionFromOtherCanvases() {
        if let other = Self.controllerWithSelection, other !== self { other.clearSelection() }
        Self.controllerWithSelection = self
    }

    var hasSelection: Bool { !selectedStrokeIndices.isEmpty || !selectedPictureIdentifiers.isEmpty }

    func clearSelection() {
        // A drag under way shows the drawing without its strokes; ending it puts them back,
        // or the canvas would go on showing a drawing the history does not know.
        if let dragStart {
            content?.setLassoPicturesHidden([])
            if !selectedStrokeIndices.isEmpty { canvas.showWithoutRecording(dragStart.drawing) }
        }
        selectedStrokeIndices = []
        selectedPictureIdentifiers = []
        dragStart = nil
        selectionView?.removeFromSuperview()
        selectionView = nil
        selectionToolbar.dismiss()
        removeArea()
        lassoedLoop = nil
        removeLoop()
        if Self.controllerWithSelection === self { Self.controllerWithSelection = nil }
    }

    var selectedStrokes: [PKStroke] {
        let strokes = canvas.drawing.strokes
        return selectedStrokeIndices.filter { index in strokes.indices.contains(index) }.map { index in strokes[index] }
    }

    var selectedPictures: [LassoPicture] {
        let selected = Set(selectedPictureIdentifiers)
        return (content?.lassoPictures() ?? []).filter { picture in selected.contains(picture.identifier) }
    }

    /// The selection's frame in the canvas's own coordinates; nil without a selection.
    var selectionFrame: CGRect? { selectionView?.frame }

    // MARK: The selection's frame

    /// The room between the selection and the frame around it, in the canvas's own points.
    private var frameMargin: CGFloat { Self.frameMargin / screenPointsPerCanvasPoint }

    /// The selected ink and pictures' extent, in the drawing's coordinates.
    private func contentBounds(strokes: [PKStroke], pictures: [LassoPicture]) -> CGRect {
        let inkBounds = strokes.reduce(CGRect.null) { bounds, stroke in bounds.union(stroke.renderBounds) }
        return pictures.reduce(inkBounds) { bounds, picture in bounds.union(picture.boundingFrame) }
    }

    private func frame(around strokes: [PKStroke], pictures: [LassoPicture]) -> CGRect {
        canvasRectangle(fromDrawing: contentBounds(strokes: strokes, pictures: pictures)).insetBy(dx: -frameMargin, dy: -frameMargin)
    }

    private func showSelectionFrame() {
        let selection = selectionView ?? makeSelectionView()
        selection.contentScale = screenPointsPerCanvasPoint
        selection.minimumSideLength = 24 / screenPointsPerCanvasPoint + 2 * frameMargin
        selection.dragPreviewInset = frameMargin
        selection.frame = frame(around: selectedStrokes, pictures: selectedPictures)
        selection.accessibilityLabel = selectionDescription
        selection.additionalAccessibilityActions = toolbarAccessibilityActions()
        if selection.superview !== canvas { canvas.addSubview(selection) }
        shownScreenScale = screenPointsPerCanvasPoint
        // A change (a colour, a move, Straighten) may change the bar's commands and place.
        selectionToolbar.refresh()
    }

    /// The canvas was zoomed or scrolled: the frame and a marked area are placed again, and
    /// drawn at the same size on screen, unless a drag is moving the frame.
    func canvasDidChangeScale() {
        guard hasSelection || isShowingLassoedArea, dragStart == nil else { return }
        let scale = screenPointsPerCanvasPoint
        if hasSelection, let selectionView {
            let expectedFrame = frame(around: selectedStrokes, pictures: selectedPictures)
            if abs(scale - shownScreenScale) > 0.001 || selectionView.frame != expectedFrame { showSelectionFrame() }
            selectionToolbar.follow()
        }
        if let lassoedLoop, loopLayer.superlayer != nil {
            if abs(scale - shownScreenScale) > 0.001 || abs(zoomScale - shownLoopZoomScale) > 0.0001 || lassoedLoop != loopInDrawing {
                loopInDrawing = lassoedLoop
                showLoop(isShowingLassoedArea ? .markedArea : .aroundSelection)
            }
        }
    }

    private var selectionDescription: String {
        let shapeCount = selectedShapeIdentifiers.count
        let imageCount = selectedPictureIdentifiers.count - shapeCount
        switch (selectedStrokeIndices.isEmpty, imageCount > 0, shapeCount > 0) {
        case (false, false, false): return "Selected ink"
        case (true, true, false): return imageCount == 1 ? "Selected image" : "Selected images"
        case (true, false, true): return shapeCount == 1 ? "Selected shape" : "Selected shapes"
        case (false, true, false): return "Selected ink and images"
        case (false, false, true): return "Selected ink and shapes"
        default: return "Selected items"
        }
    }

    private func makeSelectionView() -> SelectionFrameView {
        let selection = SelectionFrameView(frame: .zero)
        selection.dragPreviewOpacity = 1
        selection.frameChangeDidBegin = { [weak self] in self?.selectionDragDidBegin() }
        selection.frameChangeDidEnd = { [weak self] frame in self?.selectionDragDidEnd(at: frame) }
        selection.frameChangeWasCancelled = { [weak self] in self?.selectionDragWasCancelled() }
        selection.addGestureRecognizer(selectionTapRecognizer)
        // Dragging the selection must not scroll the page, or the drawing, with it.
        var ancestor: UIView? = canvas
        while let view = ancestor {
            if let scrollView = view as? UIScrollView {
                for recognizer in selection.dragRecognizers { scrollView.panGestureRecognizer.require(toFail: recognizer) }
            }
            ancestor = view.superview
        }
        selectionView = selection
        return selection
    }

    /// Whether the selection's frame is being dragged, resized or turned.
    var isDraggingSelection: Bool { dragStart != nil }
    /// The whole drawing while the selection's frame is dragged, which the canvas shows without the ink it carries.
    var drawingBeforeDrag: PKDrawing? { dragStart?.drawing }

    /// A drag of the selection's frame began; for tests too, which cannot send touches.
    func selectionDragDidBegin() {
        guard let selectionView, hasSelection else { return }
        // The loop stays where it was drawn; the frame carries the selection away from it.
        removeLoop()
        let drawing = canvas.drawing
        let pictures = selectedPictures
        dragStart = (drawing, pictures, selectionView.frame)
        selectionToolbar.suspend()
        selectionView.dragPreview = picture(of: selectedStrokes, pictures: pictures, in: selectionView.frame.insetBy(dx: frameMargin, dy: frameMargin))
        let selected = Set(selectedStrokeIndices)
        if !selected.isEmpty {
            canvas.showWithoutRecording(PKDrawing(strokes: drawing.strokes.enumerated().filter { index, _ in !selected.contains(index) }.map(\.element)))
        }
        content?.setLassoPicturesHidden(Set(selectedPictureIdentifiers))
    }

    private func selectionDragDidEnd(at frame: CGRect) {
        guard let dragStart else { return }
        self.dragStart = nil
        selectionView?.dragPreview = nil
        content?.setLassoPicturesHidden([])
        moveSelection(in: dragStart.drawing, pictures: dragStart.pictures, from: dragStart.frame, to: frame)
        // A frame that gives the selection no size moves nothing: its strokes come back.
        if canvas.drawing.strokes.count != dragStart.drawing.strokes.count { canvas.showWithoutRecording(dragStart.drawing) }
        if hasSelection { selectionToolbar.present() }
    }

    private func selectionDragWasCancelled() {
        guard let dragStart else { return }
        self.dragStart = nil
        selectionView?.dragPreview = nil
        content?.setLassoPicturesHidden([])
        if !selectedStrokeIndices.isEmpty { canvas.showWithoutRecording(dragStart.drawing) }
        if let lassoedLoop {
            loopInDrawing = lassoedLoop
            showLoop(.aroundSelection)
        }
        if hasSelection { selectionToolbar.present() }
    }

    /// Moves and resizes the selected strokes of a drawing so that the ink `frame` was
    /// around is inside `newFrame`, both selection frames in the canvas's own coordinates.
    func moveSelection(in drawing: PKDrawing, from frame: CGRect, to newFrame: CGRect) {
        moveSelection(in: drawing, pictures: selectedPictures, from: frame, to: newFrame)
    }

    /// Moves and resizes the selected strokes and pictures together, as one step of the
    /// history: the ink's change and the pictures' are made in the same turn of the run
    /// loop, which the history groups into one step.
    private func moveSelection(in drawing: PKDrawing, pictures: [LassoPicture], from frame: CGRect, to newFrame: CGRect) {
        let toDrawing = CGAffineTransform(scaleX: 1 / zoomScale, y: 1 / zoomScale)
        // The frames keep the same margin around the selection, whatever its size.
        let targetBounds = newFrame.insetBy(dx: frameMargin, dy: frameMargin).applying(toDrawing)
        guard targetBounds.width > 0, targetBounds.height > 0 else { return }
        var transform = InkLasso.transform(from: frame.insetBy(dx: frameMargin, dy: frameMargin).applying(toDrawing), to: targetBounds)
        let strokes = drawing.strokes
        let selectedStrokes = selectedStrokeIndices.filter { index in strokes.indices.contains(index) }.map { index in strokes[index] }
        // PencilKit's render bounds include padding that does not scale with the stroke's
        // points. Correct against the rebuilt ink before committing one undoable change,
        // so the frame does not jump after a resize, particularly on a zoomed-out page.
        let maximumBoundsCorrectionAttempts = 3
        let tolerance = 0.25 / zoomScale
        for _ in 0..<maximumBoundsCorrectionAttempts {
            let renderedInk = selectedStrokes.reduce(CGRect.null) { bounds, stroke in
                bounds.union(Self.stroke(stroke, ink: stroke.ink, movedBy: transform).renderBounds)
            }
            let renderedBounds = pictures.reduce(renderedInk) { bounds, picture in bounds.union(picture.boundingFrame.applying(transform)) }
            guard !renderedBounds.isNull, renderedBounds.width > 0, renderedBounds.height > 0 else { return }
            if abs(renderedBounds.minX - targetBounds.minX) < tolerance, abs(renderedBounds.minY - targetBounds.minY) < tolerance,
               abs(renderedBounds.width - targetBounds.width) < tolerance { break }
            transform = transform.concatenating(InkLasso.transform(from: renderedBounds, to: targetBounds))
        }
        if !selectedStrokes.isEmpty {
            replaceSelectedStrokes(in: drawing, showingFrame: false) { stroke in Self.stroke(stroke, ink: stroke.ink, movedBy: transform) }
        }
        if !pictures.isEmpty {
            // Each picture keeps its angle about its own middle, which the transform carries
            // along: it scales evenly and moves, but does not turn.
            let newFrames = Dictionary(uniqueKeysWithValues: pictures.map { picture in (picture.identifier, picture.frame.applying(transform)) })
            content?.moveLassoPictures(to: newFrames)
        }
        forgetLassoedLoop()
        if hasSelection { showSelectionFrame() }
    }

    /// The picture of strokes and pictures as the canvas shows them inside a frame of its
    /// own coordinates.
    private func picture(of strokes: [PKStroke], pictures: [LassoPicture], in frame: CGRect) -> UIImage? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        let drawingFrame = drawingRectangle(fromCanvas: frame)
        let screenScale = canvas.window?.screen.scale ?? canvas.traitCollection.displayScale
        let wantedScale = zoomScale * screenPointsPerCanvasPoint * screenScale
        let largestScale = Self.maximumPreviewSideInPixels / max(drawingFrame.width, drawingFrame.height)
        let scale = min(wantedScale, largestScale)
        var inkPicture: UIImage?
        // Inks are drawn as the canvas draws them, which depends on its appearance.
        canvas.traitCollection.performAsCurrent {
            if !strokes.isEmpty { inkPicture = PKDrawing(strokes: strokes).image(from: drawingFrame, scale: scale) }
        }
        guard !pictures.isEmpty else { return inkPicture }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: drawingFrame.size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            context.translateBy(x: -drawingFrame.minX, y: -drawingFrame.minY)
            for picture in pictures {
                guard let image = content?.lassoPictureImage(picture.identifier) else { continue }
                LassoAreaCapture.draw(image, in: picture.frame, turnedBy: picture.rotationRadians, context: context)
            }
            context.translateBy(x: drawingFrame.minX, y: drawingFrame.minY)
            inkPicture?.draw(in: CGRect(origin: .zero, size: drawingFrame.size))
        }
    }

    // MARK: Changing the selection

    /// A new stroke like another, in an ink of its own and moved or resized by a transform.
    ///
    /// It is built from its parts. PencilKit tells strokes apart by an identity of their own
    /// and keeps showing the version it already shows: a copy of a stroke with another ink
    /// or transform is the same stroke to it, and the canvas would not change. And the
    /// transform is applied to the points themselves, their sizes included: a stroke scaled
    /// through its `transform` is drawn broader on the canvas but comes back from the saved
    /// drawing at its old breadth. A point's size is not the width it draws, so the size is
    /// what draws the scaled width: writing halved in size is half as heavy, and stays.
    private static func stroke(_ stroke: PKStroke, ink: PKInk, movedBy transform: CGAffineTransform = .identity) -> PKStroke {
        let placement = stroke.transform.concatenating(transform)
        let sizeScale = abs(placement.a * placement.d - placement.b * placement.c).squareRoot()
        let inkType = stroke.ink.inkType
        let points = stroke.path.map { point in
            PKStrokePoint(location: point.location.applying(placement), timeOffset: point.timeOffset,
                          size: sizeScale == 1 ? point.size : CGSize(width: PencilStrokeSampler.pointSize(point.size.width,
                              forDrawnWidthScaledBy: sizeScale, inkType: inkType),
                                                                     height: PencilStrokeSampler.pointSize(point.size.height,
                                                                         forDrawnWidthScaledBy: sizeScale, inkType: inkType)),
                          opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude,
                          secondaryScale: point.secondaryScale)
        }
        // The pixel eraser's mask is in the stroke's own space and moves with it.
        let mask = stroke.mask.flatMap { mask -> UIBezierPath? in
            guard let placedMask = mask.copy() as? UIBezierPath else { return nil }
            placedMask.apply(placement)
            return placedMask
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
                        transform: .identity, mask: mask, randomSeed: stroke.randomSeed)
    }

    /// Replaces each selected stroke of a drawing and gives the canvas the result as one change.
    private func replaceSelectedStrokes(in drawing: PKDrawing, showingFrame: Bool = true, with change: (PKStroke) -> PKStroke) {
        var strokes = drawing.strokes
        for index in selectedStrokeIndices where strokes.indices.contains(index) { strokes[index] = change(strokes[index]) }
        canvas.setDrawingMadeByCanvas(PKDrawing(strokes: strokes))
        if showingFrame, hasSelection { showSelectionFrame() }
    }

    /// Draws the frame and the bar again for a selection whose shapes changed.
    func refreshSelectionFrame() {
        if hasSelection { showSelectionFrame() }
    }

    /// Gives the selected strokes a color, each keeping its own ink and opacity (`recolorSelection` also colours shapes).
    func recolorStrokes(_ color: UIColor) {
        guard !selectedStrokeIndices.isEmpty else { return }
        replaceSelectedStrokes(in: canvas.drawing) { stroke in
            Self.stroke(stroke, ink: PKInk(stroke.ink.inkType, color: color.withAlphaComponent(stroke.ink.color.cgColor.alpha)))
        }
    }

    /// The slant of the selected ink when it reads as one line of writing that runs uphill
    /// or downhill (`HandwritingTidying`), in the drawing's coordinates.
    var selectionSlant: CGFloat? {
        HandwritingTidying.slantOfLine(through: selectedStrokes.flatMap { stroke in
            stroke.path.map { point in point.location.applying(stroke.transform) }
        })
    }

    /// Turns the selected line of writing level about its middle.
    func straightenSelection() {
        guard let slant = selectionSlant else { return }
        let inkBounds = selectedStrokes.reduce(CGRect.null) { bounds, stroke in bounds.union(stroke.renderBounds) }
        guard !inkBounds.isNull else { return }
        let rotation = CGAffineTransform(translationX: inkBounds.midX, y: inkBounds.midY).rotated(by: -slant)
            .translatedBy(x: -inkBounds.midX, y: -inkBounds.midY)
        forgetLassoedLoop()
        replaceSelectedStrokes(in: canvas.drawing) { stroke in Self.stroke(stroke, ink: stroke.ink, movedBy: rotation) }
    }

    /// Smooths the tremor out of the selected strokes; their ends stay where they are.
    ///
    /// The document's history and its saved ink tell strokes apart by their creation time,
    /// point count and ends (`PDFStrokeFingerprint`), which smoothing keeps; a smoothed
    /// stroke is therefore dated a moment after the stroke it was, so it is recorded and
    /// saved as the new stroke it is, and still was written when it was during a recording
    /// (`InkRecording`).
    func smoothSelection() {
        guard !selectedStrokeIndices.isEmpty else { return }
        replaceSelectedStrokes(in: canvas.drawing) { stroke in
            let placedStroke = Self.stroke(stroke, ink: stroke.ink)
            let points = Array(placedStroke.path)
            let smoothedLocations = HandwritingTidying.smoothed(points.map(\.location))
            let smoothedPoints = zip(points, smoothedLocations).map { point, location in
                PKStrokePoint(location: location, timeOffset: point.timeOffset, size: point.size, opacity: point.opacity, force: point.force,
                              azimuth: point.azimuth, altitude: point.altitude, secondaryScale: point.secondaryScale)
            }
            guard smoothedLocations != points.map(\.location) else { return stroke }
            return PKStroke(ink: placedStroke.ink, path: PKStrokePath(controlPoints: smoothedPoints, creationDate: placedStroke.path.creationDate.addingTimeInterval(Self.smoothedStrokeDelay)),
                            transform: .identity, mask: placedStroke.mask, randomSeed: placedStroke.randomSeed)
        }
    }

    /// Removes the selected strokes and pictures as one step of the history.
    func deleteSelection() {
        let selected = Set(selectedStrokeIndices)
        let pictureIdentifiers = selectedPictureIdentifiers
        let remainingStrokes = canvas.drawing.strokes.enumerated().filter { index, _ in !selected.contains(index) }.map(\.element)
        clearSelection()
        if !selected.isEmpty { canvas.setDrawingMadeByCanvas(PKDrawing(strokes: remainingStrokes)) }
        if !pictureIdentifiers.isEmpty { content?.deleteLassoPictures(pictureIdentifiers) }
    }

    /// Adds copies of the selected strokes and page shapes a little down and to the right, and selects them. Images and
    /// text boxes are not duplicated, and their bar offers no Duplicate.
    func duplicateSelection() {
        let offset = CGAffineTransform(translationX: Self.duplicateOffset.width / zoomScale, y: Self.duplicateOffset.height / zoomScale)
        add(selectedStrokes, shapes: content?.copiedLassoShapes(selectedShapeIdentifiers) ?? [], movedBy: offset)
    }

    /// Adds strokes after all others and page shapes over everything, moved by `offset`, and selects them: one step of the
    /// history, as both are made in one turn of the run loop.
    func add(_ newStrokes: [PKStroke], shapes: [PDFCopiedShape], movedBy offset: CGAffineTransform) {
        let shapeIdentifiers = content?.addLassoShapes(shapes.map { shape in shape.transformed(by: offset) }) ?? []
        guard !newStrokes.isEmpty || !shapeIdentifiers.isEmpty else { return }
        let strokes = canvas.drawing.strokes
        let movedStrokes = newStrokes.map { stroke in Self.stroke(stroke, ink: stroke.ink, movedBy: offset) }
        if !movedStrokes.isEmpty { canvas.setDrawingMadeByCanvas(PKDrawing(strokes: strokes + movedStrokes)) }
        select(Array(strokes.count..<(strokes.count + movedStrokes.count)), pictures: shapeIdentifiers)
    }

    /// Puts the selected strokes on the pasteboard as a PencilKit drawing, which Notes and
    /// other PencilKit canvases paste as ink, and as a picture for everything else. Page
    /// shapes go as shapes, and in the drawing as the strokes that draw them. With images
    /// or text boxes selected, only the picture of the whole selection goes: Graphite pastes
    /// ink as ink, and pictures pasted as ink would be lost.
    func copySelection() {
        let strokes = selectedStrokes
        let pictures = selectedPictures
        guard !strokes.isEmpty || !pictures.isEmpty else { return }
        let shapes = content?.copiedLassoShapes(selectedShapeIdentifiers) ?? []
        let drawing = PKDrawing(strokes: strokes)
        var pasteboardItem: [String: Data] = hasSelectedImages ? [:] : LassoPasteboard.representations(of: drawing, shapes: shapes)
        if pictures.isEmpty {
            // The picture of much ink takes longer than all the rest.
            let region = selectionPictureRegion(strokes: strokes, pictures: []), quarterTurns = content?.lassoDisplayQuarterTurns ?? 0
            LassoPasteboard.copy(pasteboardItem, thenPicture: {
                LassoAreaCapture.inkImage(of: region, drawing: drawing, quarterTurnsClockwise: quarterTurns, screenPixelsPerPoint: 2)
            })
            return
        }
        if let picture = selectionPicture(), let pictureData = picture.pngData() {
            pasteboardItem[UTType.png.identifier] = pictureData
            LassoPasteboard.rememberScreenshot(picture)
        }
        LassoPasteboard.copy(pasteboardItem)
    }

    /// The selected ink and pictures alone, see-through where nothing is drawn and turned as the page is shown: what Copy
    /// and Save as Sticker… take.
    func selectionPicture() -> UIImage? {
        let strokes = selectedStrokes, pictures = selectedPictures
        guard !strokes.isEmpty || !pictures.isEmpty else { return nil }
        return LassoAreaCapture.image(of: selectionPictureRegion(strokes: strokes, pictures: pictures), drawing: PKDrawing(strokes: strokes),
                                      content: SelectedPicturesContent(controller: self, pictures: pictures), screenPixelsPerPoint: 2)
    }

    private func selectionPictureRegion(strokes: [PKStroke], pictures: [LassoPicture]) -> CGRect {
        contentBounds(strokes: strokes, pictures: pictures).insetBy(dx: -4, dy: -4)
    }

    func cutSelection() {
        copySelection()
        deleteSelection()
    }

    /// Pastes what the pasteboard holds with its middle at a point of the canvas: ink as ink,
    /// selected; an image as a picture, selected for arranging (`LassoPasteboard`).
    func paste(at point: CGPoint) {
        switch LassoPasteboard.content() {
        case .ink(let strokes): pasteInk(strokes, at: point)
        case .image(let imageData): content?.pastePicture(imageData, centeredAt: drawingPoint(fromCanvas: point))
        case nil: return
        }
    }

    /// Adds the ink on the pasteboard with its middle at a point of the canvas, and selects it.
    func pasteInk(at point: CGPoint) {
        guard case .ink(let strokes) = LassoPasteboard.content() else { return }
        pasteInk(strokes, at: point)
    }

    // MARK: Pictures of an area

    /// The area a picture is taken of, in the drawing's coordinates: the lassoed area, or
    /// the selection with its margin when it was made with a tap or has moved.
    var captureRegion: CGRect? {
        let region: CGRect
        if let lassoedLoop {
            region = InkLasso.bounds(of: lassoedLoop)
        } else if hasSelection {
            let margin = Self.frameMargin / screenPointsPerCanvasPoint / zoomScale
            region = contentBounds(strokes: selectedStrokes, pictures: selectedPictures).insetBy(dx: -margin, dy: -margin)
        } else {
            return nil
        }
        // A loop drawn past the page's edge takes the page, not the gray around it.
        let keptRegion = content.map { content in region.intersection(content.lassoDrawingBounds) } ?? region
        return keptRegion.isNull || keptRegion.isEmpty ? nil : keptRegion
    }

    /// The picture of the area: what lies under the ink, the pictures and the ink, at print
    /// resolution or the screen's when that is finer.
    func captureImage() -> UIImage? {
        guard let captureRegion else { return nil }
        let screenScale = canvas.window?.screen.scale ?? canvas.traitCollection.displayScale
        return LassoAreaCapture.image(of: captureRegion, drawing: canvas.drawing, content: content,
                                      screenPixelsPerPoint: screenScale * screenPointsPerCanvasPoint * zoomScale)
    }

    /// Takes the picture of the area and offers it in the share sheet: Copy, Save Image,
    /// sharing, and Add to Note when there is a note to add it to.
    func takeScreenshot() {
        guard let captureRegion, let image = captureImage() else { return }
        let sourceRect = canvasRectangle(fromDrawing: captureRegion)
        let name = content?.lassoCaptureName ?? "Screenshot"
        let destination = content?.lassoNoteDestination
        // The marked area has done its work; a selection stays to be worked on.
        if isShowingLassoedArea { removeArea() }
        LassoAreaCapture.presentShareSheet(for: image, name: name, destination: destination, from: canvas, sourceRect: sourceRect)
    }

    // MARK: Menus

    private enum MenuIdentifier {
        static let paste = "paste"
        static let area = "area"
    }

    /// A tap on the selection shows its bar, or hides it.
    @objc private func handleSelectionTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        endWaitForSecondTap()
        selectionToolbar.toggle()
    }

    /// The canvas's own menus, the system's: Paste where a tap found no ink, and a marked area's.
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        if (configuration.identifier as? String) == MenuIdentifier.area { return UIMenu(children: areaMenuElements()) }
        return UIMenu(children: [UIAction(title: "Paste", image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in
            guard let self else { return }
            self.paste(at: self.pastePoint)
        }])
    }

    /// The menu of an area that holds nothing selectable: its picture, and what the pasteboard
    /// holds placed in its middle.
    func areaMenuElements() -> [UIMenuElement] {
        var elements: [UIMenuElement] = [UIAction(title: "Take Screenshot", image: UIImage(systemName: "camera.viewfinder")) { [weak self] _ in
            self?.takeScreenshot()
        }]
        if let captureRegion, let liveView = content?.lassoLiveViewElement(of: captureRegion) { elements.append(liveView) }
        if LassoPasteboard.hasContent, let lassoedLoop {
            let bounds = InkLasso.bounds(of: lassoedLoop)
            elements.append(UIAction(title: "Paste", image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in
                guard let self else { return }
                self.removeArea()
                self.paste(at: CGPoint(x: bounds.midX * self.zoomScale, y: bounds.midY * self.zoomScale))
            })
        }
        return elements
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        if (configuration.identifier as? String) == MenuIdentifier.area, let lassoedLoop {
            return canvasRectangle(fromDrawing: InkLasso.bounds(of: lassoedLoop))
        }
        return CGRect(origin: pastePoint, size: .zero)
    }
}

/// The selected pictures alone, and how the page they are on is turned, for a picture of the selection.
@MainActor
private final class SelectedPicturesContent: LassoCanvasContent {
    private weak var controller: InkSelectionController?
    private let pictures: [LassoPicture]
    private let images: [String: UIImage]

    init(controller: InkSelectionController, pictures: [LassoPicture]) {
        self.controller = controller
        self.pictures = pictures
        let canvasContent = controller.content
        images = Dictionary(uniqueKeysWithValues: pictures.compactMap { picture in
            canvasContent?.lassoPictureImage(picture.identifier).map { image in (picture.identifier, image) }
        })
    }

    func lassoPictures() -> [LassoPicture] { pictures }
    func lassoPictureImage(_ identifier: String) -> UIImage? { images[identifier] }
    func moveLassoPictures(to frames: [String: CGRect]) {}
    func deleteLassoPictures(_ identifiers: [String]) {}
    func setLassoPicturesHidden(_ identifiers: Set<String>) {}
    func drawContentUnderInk(in context: CGContext, region: CGRect) {
        for picture in pictures {
            guard let image = images[picture.identifier] else { continue }
            LassoAreaCapture.draw(image, in: picture.frame, turnedBy: picture.rotationRadians, context: context)
        }
    }
    var lassoDisplayQuarterTurns: Int { controller?.content?.lassoDisplayQuarterTurns ?? 0 }
    var lassoDrawingBounds: CGRect { .infinite }
    var lassoCaptureName: String { "Selection" }
    var lassoNoteDestination: LassoNoteDestination? { nil }
    func pastePicture(_ imageData: Data, centeredAt drawingPoint: CGPoint) {}
}

extension HistoryCanvasView {
    /// Whether the lasso's selection is being dragged: the canvas then shows its drawing without the ink dragged, which is
    /// no drawing to record or to save.
    var isDraggingInkSelection: Bool { hasInkSelection && inkSelection.isDraggingSelection }
    /// The drawing with the ink a drag carries, where the drag took it from.
    var drawingWithDraggedInk: PKDrawing { (hasInkSelection ? inkSelection.drawingBeforeDrag : nil) ?? drawing }
}
#endif
