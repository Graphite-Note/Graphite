/**
 * File: HistoryCanvasView.swift
 * -----------------------------
 * Layer: UI
 * Description: A PencilKit canvas whose undo history belongs to its document rather than to the canvas.
 *
 * Authors: Bahey Shalash
 * Version: 0.42
 * Date: 27/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit
import GraphiteCore
import GraphiteApple

/// A PencilKit canvas whose undo history belongs to its document rather than to the canvas.
///
/// PencilKit records its own steps in the canvas's undo manager, aimed at the canvas: they
/// are lost when the canvas is released and would mix documents in a shared window history.
/// This canvas's undo manager records nothing. Its owner compares `recordedDrawing` with each
/// new drawing (`PencilDrawingChange`) and records the change in the document's history,
/// which undo and redo give back through `showDrawingFromHistory`.
class HistoryCanvasView: PKCanvasView {
    /// Graphite's pixel eraser, erasing on this canvas, takes the drawing on from the one given now.
    override var drawing: PKDrawing {
        didSet { if hasPixelEraser { pixelEraser.canvasDrawingWasReplaced() } }
    }

    /// The drawing as of the last change the history knows, to tell what the next change
    /// removed and added.
    var recordedDrawing = PKDrawing() {
        didSet { changeFollowsInkingStroke = false; reportedDrawingHeldBack = nil }
    }

    /// The drawing as the last report left it, while reports wait to be recorded because another device's version of the page
    /// waits for the ink (`drawingBeforeReport`). Nil while every report is recorded.
    var reportedDrawingHeldBack: PKDrawing?

    /// Whether the change since `recordedDrawing` comes from a stroke of an inking tool,
    /// which only adds a stroke after the others.
    private var changeFollowsInkingStroke = false

    /// The change from `recordedDrawing` to `drawing`, or nil when they show the same strokes.
    /// A stroke an inking tool just added after the others is recognized from its neighbour,
    /// without comparing every stroke of the drawing, so a pen-up costs the same on a full
    /// page as on an empty one (`FR-104`); any other change compares them all.
    /// - Parameter earlierDrawing: What to compare with instead of the drawing recorded.
    func changeSinceRecorded(to drawing: PKDrawing, comparedWith earlierDrawing: PKDrawing? = nil) -> PencilDrawingChange? {
        let drawingBefore = earlierDrawing ?? recordedDrawing
        if changeFollowsInkingStroke, let appendingChange = PencilDrawingChange(appendingLastStrokeOf: drawing, to: drawingBefore) {
            return appendingChange
        }
        return PencilDrawingChange(from: drawingBefore, to: drawing)
    }

    private static let discardingUndoManager: UndoManager = {
        let undoManager = UndoManager()
        undoManager.disableUndoRegistration()
        return undoManager
    }()
    override var undoManager: UndoManager? { Self.discardingUndoManager }

    /// PencilKit's lasso selection is a text input inside the canvas (for Writing Tools), and
    /// a view without an input view of its own uses its ancestor's. This empty one keeps the
    /// keyboard from covering the page when strokes are selected with a finger.
    private let emptyInputView = UIView()
    override var inputView: UIView? { emptyInputView }

    /// Ends what is under way on the canvas, before the undo history reads its drawing: a drag
    /// of the lasso's selection shows the drawing without the strokes it drags, which is not a
    /// drawing any step knows, and the step would fail and leave the history (HUNT-005).
    func endInteractionsBeforeHistory() {
        if hasInkSelection { inkSelection.clearSelection() }
    }

    /// Shows a drawing the undo history produced. The canvas reports it like any change,
    /// so what depends on the drawing follows, but it is not recorded as a new step.
    func showDrawingFromHistory(_ drawing: PKDrawing) {
        endLassoSelection()
        // Graphite's own selection is positions in the drawing, which undo changes.
        if hasInkSelection { inkSelection.clearSelection() }
        recordedDrawing = drawing
        // PencilKit draws a drawing it is given anew: the page's ink stays shown meanwhile.
        coverUntilRendered()
        self.drawing = drawing
    }

    /// Whether the canvas takes its tool from the floating palette.
    private(set) var followsToolPicker = false
    private var fixedTool: PencilToolSelection?
    /// The fixed bar's tools where the canvas is, told how large its ink shows and that it was written on.
    var pencilToolbox = PencilToolbox.shared
    /// The palette followed, to draw with its tool again when `toolForDrawing` changes.
    private(set) weak var followedToolPicker: PKToolPicker?
    /// Gives the canvas the palette's tool, as `toolForDrawing` makes it, whenever it changes.
    private var paletteToolFollower: PaletteToolFollower?

    /// The tool the canvas draws with for a tool chosen in the palette or the bar: the same
    /// one, except for the highlighter while it ignores tilt. PencilKit stores a stroke at the
    /// tool's width in the drawing whatever the canvas's zoom (INK-22), so a pen is as wide on
    /// the page at any zoom without any change to the tool. The pixel eraser is the other way
    /// round: it cuts its width on the screen, whatever the canvas's own zoom, so it is given the
    /// chosen width times the zoom on screen. PencilKit makes it 16.4 to 80.4 points of the screen
    /// wide; for any other width Graphite's own eraser erases (`PixelEraserController`, HUNT-319).
    /// While the highlighter ignores tilt, the canvas draws with an invisible stand-in and shows the stroke itself (`EvenHighlighter`): PencilKit's
    /// live stroke follows the Pencil's tilt, and changed at the lift into the even one.
    func toolForDrawing(_ chosenTool: PKTool) -> PKTool {
        if usesGraphiteTool, chosenTool is PKLassoTool { return Self.toolWhileGraphitesIsInUse }
        if let eraser = chosenTool as? PKEraserTool, eraser.eraserType != .vector, zoomScale > 0 {
            return PKEraserTool(eraser.eraserType, width: PixelEraserController.chosenWidth(of: eraser, barTool: fixedTool) * screenPointsPerDrawingPoint)
        }
        isEvenHighlighterPreferenceOn = EvenHighlighterPreference.isOn()
        guard isEvenHighlighterPreferenceOn, let highlighter = chosenTool as? PKInkingTool, highlighter.inkType == .marker,
              highlighter.color.cgColor.alpha > 0 else {
            evenHighlighterColor = nil
            return chosenTool
        }
        evenHighlighterColor = EvenHighlighter.inkColor(for: highlighter.color)
        return EvenHighlighter.invisibleStandIn(for: highlighter)
    }

    /// The topmost of the canvas's own views under PencilKit's ink, such as the drawing
    /// editor's paper and pictures; nil when PencilKit's views are the canvas's first.
    var topViewUnderInk: UIView? { nil }

    /// The color the even stroke draws in while the canvas draws with the highlighter's invisible
    /// stand-in (`EvenHighlighter.inkColor(for:)`).
    private(set) var evenHighlighterColor: UIColor?
    /// The preference as the canvas's tool was last made, to make it again when it changes.
    private var isEvenHighlighterPreferenceOn = false
    private var evenHighlighterPreferenceObserver: NSObjectProtocol?

    /// Settings, or the highlighter's options on the bar, can change the preference while the
    /// canvas is shown: its tool is made again, so the stand-in is never left in use without it.
    private func followEvenHighlighterPreference() {
        guard evenHighlighterPreferenceObserver == nil else { return }
        evenHighlighterPreferenceObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, EvenHighlighterPreference.isOn() != self.isEvenHighlighterPreferenceOn else { return }
                self.retakeChosenTool()
            }
        }
    }

    /// Whether the canvas hears of a change in the preference: while it is in a window.
    var isFollowingEvenHighlighterPreference: Bool { evenHighlighterPreferenceObserver != nil }

    /// A canvas out of a window shows nothing; its registration would otherwise last as long as the process.
    private func stopFollowingEvenHighlighterPreference() {
        if let evenHighlighterPreferenceObserver { NotificationCenter.default.removeObserver(evenHighlighterPreferenceObserver) }
        evenHighlighterPreferenceObserver = nil
    }

    /// Takes the chosen tool again, after what `toolForDrawing` returns has changed.
    func retakeChosenTool() {
        if let fixedTool {
            if fixedTool.kind.drawsInk { drawWith(fixedTool.tool) }
        } else if followsToolPicker, let followedToolPicker, let selectedTool = Self.selectedTool(of: followedToolPicker) {
            drawWith(selectedTool)
        }
    }

    /// Draws with the tool `toolForDrawing` makes of a chosen one, or erases with Graphite's own
    /// pixel eraser at a width PencilKit's cannot make on the screen.
    private func drawWith(_ chosenTool: PKTool) {
        tool = toolForDrawing(chosenTool)
        if window != nil { pencilToolbox.followInkScale(onScreen: Double(screenPointsPerDrawingPoint)) }
        let graphiteEraserWidth = PixelEraserController.widthBeyondPencilKit(of: chosenTool, barTool: fixedTool,
                                                                             screenPointsPerDrawingPoint: screenPointsPerDrawingPoint)
        if graphiteEraserWidth != nil || hasPixelEraser { pixelEraser.chosenWidth = graphiteEraserWidth; applyDrawingEnabled() }
    }

    private var hasPixelEraser = false
    /// Graphite's pixel eraser on this canvas, for the widths PencilKit's cannot make (`PixelEraserController`).
    private(set) lazy var pixelEraser: PixelEraserController = {
        hasPixelEraser = true
        return PixelEraserController(canvas: self)
    }()

    /// How large a point of the drawing is on screen, through the canvas's zoom and whatever
    /// scales the canvas itself, as a PDF view scales its pages.
    var screenPointsPerDrawingPoint: CGFloat {
        guard window != nil else { return zoomScale }
        return zoomScale * convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: nil).width
    }

    /// The zoom the canvas's eraser was last made for.
    private var eraserZoomScale: CGFloat = 1

    /// The tool chosen in the fixed bar or the palette, before `toolForDrawing` changes it;
    /// nil when the bar's choice draws no ink, or nothing is followed yet.
    var chosenTool: PKTool? {
        if let fixedTool { return fixedTool.kind.drawsInk ? fixedTool.tool : nil }
        guard followsToolPicker, let followedToolPicker else { return nil }
        return Self.selectedTool(of: followedToolPicker)
    }

    /// How many strokes PencilKit began on the canvas, for telling a line that drew nothing (`PencilAnswerWatch`).
    private(set) var strokesBegun = 0

    /// PencilKit began a stroke with the canvas's tool (`PKCanvasViewDelegate.canvasViewDidBeginUsingTool`).
    func toolUseDidBegin() {
        strokesBegun += 1
        pencilToolbox.wasUsed()
        if window != nil { pencilToolbox.followInkScale(onScreen: Double(screenPointsPerDrawingPoint)) }
        changeFollowsInkingStroke = tool is PKInkingTool
        // A stroke begun while the canvas is covered shows at once, never under the cover's mask.
        renderCover.strokeDidBegin()
        PencilWritingTrace.strokeDidBegin(on: self)
    }

    private static func selectedTool(of toolPicker: PKToolPicker) -> PKTool? {
        toolPicker.selectedToolItem.tool
    }

    /// Gives the canvas its tool: the fixed tool bar's when there is one, else the floating
    /// palette's, whose changes the canvas then follows. Either can ask for Graphite's
    /// lasso instead of a tool to draw with.
    func takeTool(from toolPicker: PKToolPicker, fixedTool newFixedTool: PencilToolSelection?) {
        if let newFixedTool {
            if followsToolPicker { stopFollowing(toolPicker) }
            guard newFixedTool != fixedTool else { return }
            fixedTool = newFixedTool
            selectsInk = newFixedTool.kind == .lasso
            pointsWithLaser = newFixedTool.kind == .laser
            placesTextBoxes = newFixedTool.kind == .text
            marksText = newFixedTool.kind == .textHighlighter
            laysTape = newFixedTool.kind == .tape
            // The lasso, the laser, the text tool, the text highlighter and tape are Graphite's own;
            // PencilKit's tool stays what it was and draws nothing.
            if newFixedTool.kind.drawsInk { drawWith(newFixedTool.tool) } else if hasPixelEraser { pixelEraser.chosenWidth = nil }
            isRulerActive = newFixedTool.isRulerActive
        } else if !followsToolPicker {
            fixedTool = nil
            // The floating palette has no text highlighter; its pages mark text from the selection menu.
            marksText = false
            followsToolPicker = true
            followedToolPicker = toolPicker
            let follower = PaletteToolFollower(canvas: self)
            toolPicker.addObserver(follower)
            paletteToolFollower = follower
            isRulerActive = toolPicker.isRulerActive
            // Observers hear only later changes; start with the tool already selected.
            retakeChosenTool()
            takePaletteInkSelection()
            // Any window's change: each canvas reads its own window's modes again.
            paletteInkSelectionObserver = NotificationCenter.default.addObserver(forName: PaletteInkSelection.didChange, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.takePaletteInkSelection() }
            }
        }
    }

    /// The window whose palette modes the canvas last took; a canvas laid out again in the
    /// same window keeps what it has.
    private weak var paletteWindowScene: UIWindowScene?

    /// Takes Graphite's tools as this window's palette has them (`PaletteInkSelection`).
    private func takePaletteInkSelection() {
        guard followsToolPicker else { return }
        paletteWindowScene = window?.windowScene
        let inkSelection = PaletteInkSelection.of(window?.windowScene)
        selectsInk = inkSelection.isOn
        pointsWithLaser = inkSelection.pointsWithLaser
        placesTextBoxes = inkSelection.placesTextBoxes
        laysTape = inkSelection.laysTape
    }

    /// A tool was chosen in the palette this canvas follows: Graphite's tools are put away in
    /// this window, and the canvas draws with the tool.
    fileprivate func paletteToolWasChosen() {
        PaletteInkSelection.of(window?.windowScene).endForChosenTool()
        retakeChosenTool()
    }

    /// Stops following the palette, before the canvas is released or takes the fixed bar's tool.
    func stopFollowing(_ toolPicker: PKToolPicker) {
        if let paletteToolFollower { toolPicker.removeObserver(paletteToolFollower) }
        paletteToolFollower = nil
        followedToolPicker = nil
        followsToolPicker = false
        if let paletteInkSelectionObserver { NotificationCenter.default.removeObserver(paletteInkSelectionObserver) }
        paletteInkSelectionObserver = nil
    }

    private var paletteInkSelectionObserver: NSObjectProtocol?

    // MARK: Selecting ink

    private(set) var hasInkSelection = false
    /// Graphite's lasso on this canvas (`InkSelectionController`).
    private(set) lazy var inkSelection: InkSelectionController = {
        hasInkSelection = true
        return InkSelectionController(canvas: self)
    }()

    /// Whether the canvas selects ink with Graphite's lasso instead of drawing.
    var selectsInk: Bool {
        get { hasInkSelection && inkSelection.isActive }
        set {
            guard newValue != selectsInk else { return }
            inkSelection.isActive = newValue
            applyDrawingEnabled()
        }
    }

    /// A hand's touches landed or moved on the page (`PalmRejectionRecognizer`): with finger
    /// drawing, a stroke the hand began is taken back. PencilKit's drawing never waits for
    /// palm rejection, so the stroke is looked at on the next turn of the main queue, once
    /// PencilKit has begun it. It is cancelled only when every touch the drawing recognizer
    /// follows is one of the hand's and Apple Pencil is not on the screen
    /// (`PalmRejection.isStrokeDrawnByHand`): a Pencil stroke is never cancelled, even when a
    /// Pencil touch was not seen by `PencilActivity`.
    func takeBackStroke(ofHand handTouches: [UITouch]) {
        guard drawingPolicy == .anyInput else { return }
        for handTouch in handTouches { pendingHandTouches.add(handTouch) }
        guard !isHandStrokeCheckScheduled else { return }
        isHandStrokeCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.takeBackStrokeOfPendingHand() }
        }
    }

    /// The hand's touches waiting for the next look at the stroke, held weakly as UIKit owns them.
    private let pendingHandTouches = NSHashTable<UITouch>.weakObjects()
    private var isHandStrokeCheckScheduled = false

    private func takeBackStrokeOfPendingHand() {
        isHandStrokeCheckScheduled = false
        let handTouchLocations = pendingHandTouches.allObjects
            .filter { handTouch in handTouch.phase != .ended && handTouch.phase != .cancelled }
            .map { handTouch in handTouch.location(in: self) }
        pendingHandTouches.removeAllObjects()
        let recognizer = drawingGestureRecognizer
        let drawingTouchLocations = (0..<recognizer.numberOfTouches).map { touchIndex in recognizer.location(ofTouch: touchIndex, in: self) }
        guard drawingPolicy == .anyInput,
              PalmRejection.isStrokeDrawnByHand(drawingTouchLocations: drawingTouchLocations, handTouchLocations: handTouchLocations,
                                                isPencilTouching: PencilActivity.isPencilTouching(at: PencilActivity.now)) else { return }
        // Whether PencilKit has begun the stroke yet or not, starting over drops it.
        recognizer.isEnabled = false
        recognizer.isEnabled = true
    }

    /// True while something other than drawing has the canvas, as arranging pictures has.
    var isDrawingSuspended = false {
        didSet { if isDrawingSuspended != oldValue { applyDrawingEnabled() } }
    }

    /// Turns PencilKit's drawing off while one of Graphite's own tools has the canvas, and on again after.
    func applyDrawingEnabled() {
        if usesGraphiteTool {
            if tool is PKLassoTool { tool = Self.toolWhileGraphitesIsInUse }
        } else if chosenTool is PKLassoTool, !(tool is PKLassoTool) {
            retakeChosenTool()
        }
        let erasesWithGraphite = hasPixelEraser && pixelEraser.erases(whileAnotherToolIsInUse: usesGraphiteTool)
        isDrawingEnabled = !usesGraphiteTool && !erasesWithGraphite
    }

    // MARK: Pointing

    private var hasLaserPointer = false
    /// The laser pointer on this canvas (`LaserPointerController`).
    private(set) lazy var laserPointer: LaserPointerController = {
        hasLaserPointer = true
        return LaserPointerController(canvas: self)
    }()

    /// Whether the canvas points with the laser instead of drawing.
    var pointsWithLaser: Bool {
        get { hasLaserPointer && laserPointer.isActive }
        set {
            guard newValue != pointsWithLaser else { return }
            laserPointer.isActive = newValue
            applyDrawingEnabled()
        }
    }

    // MARK: Placing text

    private var hasTextBoxTool = false
    /// The text tool on this canvas (`TextBoxToolController`).
    private(set) lazy var textBoxTool: TextBoxToolController = {
        hasTextBoxTool = true
        return TextBoxToolController(canvas: self)
    }()

    /// Where the text tool tapped, in the window; set by the owner of a PDF page's canvas.
    /// Without it the tool places nothing.
    var textToolTapped: ((CGPoint) -> Void)?

    /// Whether the canvas places text boxes instead of drawing.
    var placesTextBoxes: Bool {
        get { hasTextBoxTool && textBoxTool.isActive }
        set {
            guard newValue != placesTextBoxes else { return }
            textBoxTool.isActive = newValue
            applyDrawingEnabled()
        }
    }

    // MARK: Marking text

    /// The text highlighter on this canvas, made the first time it is chosen; `marksText` turns it on
    /// (`TextHighlighterTool.swift`).
    var textHighlighter: TextHighlighterToolController?

    /// Where the text highlighter is dragged, in the window; set by the owner of a PDF page's canvas.
    /// Without it the tool marks nothing.
    var textHighlighterDragged: ((TextHighlighterDrag) -> Void)?

    /// The Tape tool on this canvas, made the first time it is chosen; `laysTape` turns it on (`PDFTapeInteraction`).
    var tapeTool: TextHighlighterToolController?
    /// A drag or a tap of the Tape tool, set by the owner of a PDF page's canvas. Without it the tool lays nothing.
    var tapeDragged: ((TextHighlighterDrag) -> Void)?

    /// Scrolling and zooming move the lasso's selection with the drawing; its frame and a
    /// marked area are placed again, at the same size on screen.
    override func layoutSubviews() {
        super.layoutSubviews()
        if hasInkSelection { inkSelection.canvasDidChangeScale() }
        if zoomScale != eraserZoomScale {
            eraserZoomScale = zoomScale
            if tool is PKEraserTool { retakeChosenTool() }
        }
    }

    /// Gives the canvas a drawing it made from its own, as when Graphite's lasso moves,
    /// recolors or adds strokes. The canvas reports it like a stroke just drawn, so its
    /// owner records the change, but no shape is looked for in it.
    func setDrawingMadeByCanvas(_ drawing: PKDrawing) {
        expect(.isMadeByCanvas)
        self.drawing = drawing
    }

    // MARK: Shapes kept apart from the ink

    /// Whether the shape a held pen stroke shows is kept apart from the ink, as a PDF page keeps it as a shape of its own:
    /// the stroke then never joins the drawing. A drawing keeps every shape as a stroke.
    func keepsShapeApart(_ shape: RecognizedShape) -> Bool { false }

    /// Keeps a held stroke's shape apart from the ink, given in the drawing's coordinates with the pen's color and drawn
    /// width; false when it could not, and the shape becomes a stroke.
    func keepShapeApart(_ shape: RecognizedShape, color: UIColor, width: CGFloat) -> Bool { false }

    // MARK: Shapes

    /// True while the canvas shows a drawing its owner is not to record: the shape a stroke
    /// became, which the change being handled already includes, or the drawing without the
    /// strokes a selection is dragging.
    private(set) var isShowingWithoutRecording = false

    func showWithoutRecording(_ drawing: PKDrawing) {
        isShowingWithoutRecording = true
        self.drawing = drawing
        isShowingWithoutRecording = false
    }

    /// What is known about the stroke the canvas is about to report.
    private enum ArrivingStroke: Equatable {
        /// It was held at its end while its shape showed over it, and becomes that very shape,
        /// given in the drawing's coordinates.
        case awaitsItsShape(RecognizedShape)
        /// The canvas made it itself, as a shape or with Graphite's lasso, and it stays as it is.
        case isMadeByCanvas
    }
    private var arrivingStroke: ArrivingStroke?
    private var arrivingStrokeExpiry: DispatchWorkItem?

    /// Whether the canvas waits for PencilKit to report a stroke that has ended, which is not in its drawing yet and is
    /// to become what is known about it (a held stroke's shape): only that report may ask for the drawing to record.
    var awaitsArrivingStroke: Bool { arrivingStroke != nil }

    /// How long a stroke may take to arrive. One that never does, as one PencilKit
    /// discarded, leaves nothing waiting for the next stroke.
    private static let strokeArrivalTime: TimeInterval = 1

    /// A stroke PencilKit was told to discard, for a held shape. It drops a short one, but reports a longer one all the
    /// same once its recognizer is on again after the lift, and the page then held the rough stroke beside its shape.
    private struct DiscardedStroke {
        /// The stroke began before this; the next one, or the shape made of this one, is newer.
        let discardDate: Date
        /// When the touch lifted; nil while it is still down.
        var liftDate: Date?
    }
    private var discardedStroke: DiscardedStroke?
    /// The time of day PencilKit dates its strokes with; a test gives its own.
    var currentDate: () -> Date = Date.init

    /// What the canvas shows, without the stroke it had PencilKit discard, when PencilKit has reported that one after all.
    private func drawingWithoutDiscardedStroke() -> PKDrawing {
        guard let discardedStroke, let newestStroke = drawing.strokes.last else { return drawing }
        if let liftDate = discardedStroke.liftDate, currentDate().timeIntervalSince(liftDate) > Self.strokeArrivalTime {
            self.discardedStroke = nil
            return drawing
        }
        guard drawing.strokes.count > drawingBeforeReport.strokes.count, newestStroke.path.creationDate < discardedStroke.discardDate else { return drawing }
        self.discardedStroke = nil
        let keptDrawing = PKDrawing(strokes: drawing.strokes.dropLast())
        showReplacingStrokeJustDrawn(keptDrawing)
        return keptDrawing
    }

    private func expect(_ stroke: ArrivingStroke) {
        arrivingStroke = stroke
        arrivingStrokeExpiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in self?.arrivingStroke = nil }
        arrivingStrokeExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.strokeArrivalTime, execute: expiry)
    }

    /// The drawing to record for the change the canvas just reported, asked once for each
    /// change. A highlighter stroke just drawn takes one width when the highlighter ignores
    /// tilt (`EvenHighlighter`). With the shape tool on, or after a hold at the end of the
    /// stroke, a stroke just drawn is replaced by its shape. The canvas then shows what the
    /// stroke became.
    func drawingAfterShapeRecognition(shapeToolIsOn: Bool) -> PKDrawing {
        let reportedDrawing = drawingWithoutDiscardedStroke()
        let expectation = arrivingStroke
        arrivingStroke = nil
        arrivingStrokeExpiry?.cancel()
        arrivingStrokeExpiry = nil
        if expectation == .isMadeByCanvas { return reportedDrawing }
        var shapeShownAtHold: RecognizedShape?
        if case .awaitsItsShape(let shape) = expectation { shapeShownAtHold = shape }
        let strokeWasHeld = shapeShownAtHold != nil
        if strokeWasHeld { removeShapePreview() }
        // A scribble over ink takes the ink away with it, before a shape is looked for in it.
        if !strokeWasHeld, let erasedDrawing = drawingErasingScribble(reportedDrawing) { return erasedDrawing }
        let evenDrawing = drawingWithEvenHighlighterStroke(reportedDrawing)
        let drawnDrawing = evenDrawing ?? reportedDrawing
        // One stroke more than before is, nearly always, a stroke just drawn. An even
        // highlighter stroke leaves its even footprint, so a shape dragged from a hold is even too.
        if drawnDrawing.strokes.count == drawingBeforeReport.strokes.count + 1, let newStroke = drawnDrawing.strokes.last {
            rememberFootprint(of: newStroke)
        }
        // A held stroke becomes the shape that was shown, not whatever a second recognition makes of it.
        let shapedDrawingOrNil: PKDrawing?
        if let shapeShownAtHold {
            shapedDrawingOrNil = PencilShapes.replacingNewStroke(in: drawnDrawing, previousDrawing: drawingBeforeReport, with: shapeShownAtHold)
        } else if shapeToolIsOn {
            shapedDrawingOrNil = PencilShapes.replacingNewStroke(in: drawnDrawing, previousDrawing: drawingBeforeReport)
        } else {
            shapedDrawingOrNil = nil
        }
        guard let shapedDrawing = shapedDrawingOrNil else {
            if let evenDrawing { showReplacingStrokeJustDrawn(evenDrawing) }
            return drawnDrawing
        }
        showReplacingStrokeJustDrawn(shapedDrawing)
        // Apple Pencil Pro taps when a stroke snaps to a shape; after a hold it already has.
        if !strokeWasHeld, let shapeBounds = shapedDrawing.strokes.last?.renderBounds {
            shapeHaptics.play(.shapeRecognized, at: CGPoint(x: shapeBounds.midX * zoomScale, y: shapeBounds.midY * zoomScale))
        }
        return shapedDrawing
    }

    /// Plays a stroke becoming its shape, or a scribble erasing, where it is, through `HapticMoment`'s pace.
    lazy var shapeHaptics = HapticPlayer(view: self, currentSeconds: { CACurrentMediaTime() })

    /// The drawing with the marker stroke just drawn at one width, the tool's, when the
    /// highlighter ignores tilt; nil when there is no such stroke or the preference is off.
    /// A stroke of the invisible stand-in always takes the highlighter's ink.
    private func drawingWithEvenHighlighterStroke(_ reportedDrawing: PKDrawing) -> PKDrawing? {
        drawingWithEvenStrokeJustDrawn(reportedDrawing) ?? drawingWithStandInStrokesMadeVisible(reportedDrawing)
    }

    /// The drawing with the one stroke just drawn made even, or nil when the report is not one highlighter stroke more.
    private func drawingWithEvenStrokeJustDrawn(_ reportedDrawing: PKDrawing) -> PKDrawing? {
        // Asked at every stroke: the comparison of the whole drawing waits until a
        // highlighter stroke has arrived to be looked at.
        guard let lastStroke = reportedDrawing.strokes.last, evenHighlighterInk != nil || EvenHighlighter.isInvisible(lastStroke.ink),
              reportedDrawing.strokes.count == drawingBeforeReport.strokes.count + 1,
              reportedDrawing.strokes.last?.ink.inkType == .marker,
              let change = changeSinceRecorded(to: reportedDrawing, comparedWith: drawingBeforeReport), let newStrokeIndex = change.appendedStrokeIndex,
              newStrokeIndex < reportedDrawing.strokes.count,
              let evenStroke = evenHighlighterStroke(reportedDrawing.strokes[newStrokeIndex]) else { return nil }
        var strokes = reportedDrawing.strokes
        strokes[newStrokeIndex] = evenStroke
        return PKDrawing(strokes: strokes)
    }

    /// The drawing with the strokes of the invisible stand-in among those it reports anew in the highlighter's ink, or
    /// nil when there are none. When the drawing grew by more than one stroke before PencilKit reported it, the stroke
    /// just drawn is not told apart, and a stand-in stroke stayed invisible, and was saved so, once the band shown
    /// while drawing went (HUNT-431). Only the strokes past those recorded are looked at, and always the last.
    private func drawingWithStandInStrokesMadeVisible(_ reportedDrawing: PKDrawing) -> PKDrawing? {
        var strokes = reportedDrawing.strokes
        let newStrokeCount = max(1, strokes.count - drawingBeforeReport.strokes.count)
        var madeVisible = false
        for strokeIndex in strokes.indices.suffix(newStrokeCount) where EvenHighlighter.isInvisible(strokes[strokeIndex].ink) {
            guard let visibleStroke = evenHighlighterStroke(strokes[strokeIndex]) else { continue }
            strokes[strokeIndex] = visibleStroke
            madeVisible = true
        }
        return madeVisible ? PKDrawing(strokes: strokes) : nil
    }

    /// The ink of the canvas's highlighter, while it is in use and ignores tilt: the real
    /// one, not its invisible stand-in's. Nil otherwise.
    private var evenHighlighterInk: PKInk? {
        guard zoomScale > 0, let inkingTool = tool as? PKInkingTool, inkingTool.inkType == .marker else { return nil }
        if EvenHighlighter.isInvisible(inkingTool.ink) {
            return PKInk(.marker, color: evenHighlighterColor ?? EvenHighlighter.inkColor(for: inkingTool.color.withAlphaComponent(1)))
        }
        return EvenHighlighterPreference.isOn() ? PKInk(.marker, color: EvenHighlighter.inkColor(for: inkingTool.color)) : nil
    }

    /// The stroke at the width of the canvas's highlighter, in its ink, when it is a
    /// highlighter stroke and the highlighter ignores tilt; nil otherwise. A stroke of the
    /// invisible stand-in, as one that arrives after the tool changed, never stays invisible.
    private func evenHighlighterStroke(_ stroke: PKStroke) -> PKStroke? {
        let isInvisible = EvenHighlighter.isInvisible(stroke.ink)
        let standInInk = PKInk(.marker, color: evenHighlighterColor ?? EvenHighlighter.inkColor(for: stroke.ink.color.withAlphaComponent(1)))
        guard let ink = evenHighlighterInk ?? (isInvisible ? standInInk : nil),
              zoomScale > 0 else { return nil }
        // The tool's width is the stroke's in the drawing, at any zoom of the canvas.
        let toolWidth = (tool as? PKInkingTool).map { inkingTool in inkingTool.inkType == .marker ? inkingTool.width : nil } ?? nil
        let drawnWidth = Array(stroke.path).first.map { point in point.size.width * EvenHighlighter.chiselLengthPerPointSize } ?? 0
        return EvenHighlighter.evenStroke(stroke, width: toolWidth ?? drawnWidth, ink: ink)
    }

    // MARK: Footprints

    /// The footprint each tool left in its newest stroke, by ink and width, for every canvas.
    /// A shape made while the Pencil is still down has no stroke of its own to take it from.
    private static var footprintsByTool: [String: StrokeFootprint] = [:]

    private static func footprintKey(inkType: PKInk.InkType, width: CGFloat) -> String {
        "\(inkType.rawValue)|\((width * 100).rounded())"
    }

    private func rememberFootprint(of stroke: PKStroke) {
        guard let inkingTool = tool as? PKInkingTool, inkingTool.inkType == stroke.ink.inkType, let footprint = StrokeFootprint(averaging: stroke) else { return }
        Self.footprintsByTool[Self.footprintKey(inkType: inkingTool.inkType, width: inkingTool.width)] = footprint
    }

    /// Nil until a stroke has been drawn with the tool at its present width.
    static func footprint(of inkingTool: PKInkingTool) -> StrokeFootprint? {
        footprintsByTool[footprintKey(inkType: inkingTool.inkType, width: inkingTool.width)]
    }

    // MARK: Hold to make a shape

    /// Resting the Pencil at the end of a stroke turns the stroke into its shape, as in
    /// Apple Notes (`StrokeHoldPreference`), and moving it on from there stretches the shape.
    ///
    /// PencilKit gives no way to change a stroke while it is drawn, or to end it before the
    /// Pencil lifts; it can only be made to discard it, and even then it goes on showing the
    /// stroke until the lift. So the shape is shown over the stroke when the Pencil rests,
    /// and takes the stroke's place when PencilKit reports the stroke after the lift. When
    /// the Pencil moves on instead, PencilKit's stroke is discarded, so that it grows no
    /// tail, the shape follows the Pencil, and the canvas adds it as a stroke of its own at
    /// the lift. That stroke needs the tool's footprint: with a tool that has not drawn a
    /// stroke yet, moving on goes back to drawing the stroke.
    ///
    /// A shape the canvas's owner keeps apart from the ink (`keepsShapeApart`) needs no
    /// stroke at all: PencilKit's is discarded as soon as the Pencil rests, so the drawing
    /// never holds it, nothing is left of it after the lift, and Undo takes back one step.
    private enum HeldShape {
        /// `shape` is in the canvas's coordinates, as shown; `drawingShape` is the same shape in the drawing's.
        case overStroke(shape: RecognizedShape, drawingShape: RecognizedShape, heldPoint: CGPoint)
        case dragged(shape: RecognizedShape, heldPoint: CGPoint, draggedPoint: CGPoint, ink: PKInk, footprint: StrokeFootprint)
        /// A shape the owner keeps apart, stretched once `draggedPoint` is set; `width` is in the drawing's points.
        case apart(shape: RecognizedShape, heldPoint: CGPoint, draggedPoint: CGPoint?, ink: PKInk, width: CGFloat, footprint: StrokeFootprint?)
    }
    private var heldShape: HeldShape?
    /// Whether a held shape waits for the lift to be added, with PencilKit's own stroke discarded, so that it reports none:
    /// one being stretched, or one kept apart from the ink.
    var isDraggingHeldShape: Bool {
        switch heldShape {
        case .dragged, .apart: true
        case .overStroke, nil: false
        }
    }

    private lazy var strokeHoldRecognizer: StrokeHoldRecognizer = {
        let recognizer = StrokeHoldRecognizer(target: nil, action: nil)
        recognizer.tracksTouch = { [weak self] touch in
            guard let self, StrokeHoldPreference.isOn(), self.tool is PKInkingTool, self.isDrawingEnabled, self.drawingGestureRecognizer.isEnabled else { return false }
            return self.drawingGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: touch.type.rawValue))
        }
        recognizer.touchDidRest = { [weak self] strokePoints in self?.strokeTouchDidRest(afterStrokeThrough: strokePoints) }
        recognizer.touchDidMove = { [weak self] point, leftRestingPlace in self?.strokeTouchDidMove(to: point, leftRestingPlace: leftRestingPlace) }
        recognizer.touchDidEnd = { [weak self] wasCancelled in self?.strokeTouchDidEnd(wasCancelled: wasCancelled) }
        return recognizer
    }()
    private let shapePreviewLayer = CAShapeLayer()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { for recognizer in [strokeHoldRecognizer, evenStrokeFollower] where recognizer.view == nil { addGestureRecognizer(recognizer) } }
        if window != nil { followEvenHighlighterPreference() } else { stopFollowingEvenHighlighterPreference() }
        if window == nil, hasLaserPointer { laserPointer.canvasLeftWindow() }
        // Another window has modes of its own.
        if let windowScene = window?.windowScene, windowScene !== paletteWindowScene { takePaletteInkSelection() }
    }

    var isShowingShapePreview: Bool { shapePreviewLayer.superlayer != nil }

    /// How wide the shape shows, in the drawing's points, to compare with the stroke it becomes.
    var shapePreviewWidthInDrawing: CGFloat { zoomScale > 0 ? shapePreviewLayer.lineWidth / zoomScale : 0 }

    /// The touch drawing a stroke has rested. The stroke runs through the points, in the
    /// canvas's own coordinates; when it is a shape, the shape is shown.
    func strokeTouchDidRest(afterStrokeThrough strokePoints: [CGPoint]) {
        // A shape whose stroke is discarded stays: the stroke it came from is gone.
        if isDraggingHeldShape { return }
        guard zoomScale > 0, let inkingTool = tool as? PKInkingTool, let heldPoint = strokePoints.last,
              let drawingShape = ShapeRecognizer.recognizeHeldStroke(canvasPoints: strokePoints, zoomScale: Double(zoomScale)) else { return }
        let shape = drawingShape.transformed(scale: Double(zoomScale), rotation: 0, about: .zero)
        let width = Self.drawnWidth(of: inkingTool)
        // A highlighter's shape stays a stroke: a shape of a page is opaque or evenly faint, not ink the text shows through.
        if inkingTool.inkType != .marker, keepsShapeApart(drawingShape) {
            discardStrokeBeingDrawn()
            heldShape = .apart(shape: shape, heldPoint: heldPoint, draggedPoint: nil, ink: inkingTool.ink, width: width,
                               footprint: Self.footprint(of: inkingTool))
        } else {
            heldShape = .overStroke(shape: shape, drawingShape: drawingShape, heldPoint: heldPoint)
            // The shape shows instead of the highlighter's stroke, which comes back if the stroke goes on.
            removeEvenStrokeLayer()
        }
        showShapePreview(shape, color: shownColor(of: inkingTool.ink), width: width)
        // Apple Pencil Pro taps when the stroke snaps to its shape.
        shapeHaptics.play(.shapeRecognized, at: heldPoint)
    }

    /// The touch drawing a stroke moved to a point in the canvas's own coordinates.
    func strokeTouchDidMove(to point: CGPoint, leftRestingPlace: Bool) {
        switch heldShape {
        case .overStroke(let shape, _, let heldPoint):
            // A resting hand trembles; the shape follows only once the hand has left.
            guard leftRestingPlace else { return }
            guard let inkingTool = tool as? PKInkingTool, let footprint = Self.footprint(of: inkingTool) else {
                // The stroke goes on: PencilKit is still drawing it.
                heldShape = nil
                removeShapePreview()
                if !evenStrokePoints.isEmpty { showEvenStroke(predicted: []) }
                return
            }
            discardStrokeBeingDrawn()
            heldShape = .dragged(shape: shape, heldPoint: heldPoint, draggedPoint: point, ink: inkingTool.ink, footprint: footprint)
            showShapePreview(shape.dragging(from: heldPoint, to: point), color: shownColor(of: inkingTool.ink),
                width: PencilStrokeSampler.drawnWidth(ofPointSize: footprint.size.width, inkType: inkingTool.inkType))
        case .dragged(let shape, let heldPoint, _, let ink, let footprint):
            heldShape = .dragged(shape: shape, heldPoint: heldPoint, draggedPoint: point, ink: ink, footprint: footprint)
            showShapePreview(shape.dragging(from: heldPoint, to: point), color: shownColor(of: ink),
                width: PencilStrokeSampler.drawnWidth(ofPointSize: footprint.size.width, inkType: ink.inkType))
        case .apart(let shape, let heldPoint, let draggedPoint, let ink, let width, let footprint):
            // A resting hand trembles; the shape follows only once the hand has left.
            guard leftRestingPlace || draggedPoint != nil else { return }
            heldShape = .apart(shape: shape, heldPoint: heldPoint, draggedPoint: point, ink: ink, width: width, footprint: footprint)
            showShapePreview(shape.dragging(from: heldPoint, to: point), color: shownColor(of: ink), width: width)
        case nil:
            break
        }
    }

    /// The touch drawing a stroke lifted, or was cancelled.
    func strokeTouchDidEnd(wasCancelled: Bool) {
        discardedStroke?.liftDate = currentDate()
        defer { heldShape = nil; resumeDrawing() }
        switch heldShape {
        case .overStroke(_, let drawingShape, _):
            // The shape stays until PencilKit reports the stroke, which then becomes it.
            if wasCancelled { removeShapePreview() } else { expect(.awaitsItsShape(drawingShape)) }
        case .dragged(let shape, let heldPoint, let draggedPoint, let ink, let footprint):
            removeShapePreview()
            guard !wasCancelled, zoomScale > 0 else { return }
            // From the canvas's coordinates to the drawing's.
            let drawingShape = shape.dragging(from: heldPoint, to: draggedPoint).transformed(scale: 1 / Double(zoomScale), rotation: 0, about: .zero)
            appendShapeStroke(drawingShape, ink: ink, footprint: footprint)
        case .apart(let shape, let heldPoint, let draggedPoint, let ink, let width, let footprint):
            guard !wasCancelled, zoomScale > 0 else { removeShapePreview(); return }
            // Without a drag the shape is the recognized one: its end need not be where the Pencil rested.
            let shownShape = draggedPoint.map { draggedPoint in shape.dragging(from: heldPoint, to: draggedPoint) } ?? shape
            let drawingShape = shownShape.transformed(scale: 1 / Double(zoomScale), rotation: 0, about: .zero)
            if keepShapeApart(drawingShape, color: ink.color, width: width) {
                removeShapePreviewOnceItsShapeShows()
                return
            }
            removeShapePreview()
            appendShapeStroke(drawingShape, ink: ink, footprint: footprint ?? Self.footprint(drawing: width, inkType: ink.inkType))
        case nil:
            break
        }
    }

    /// Adds a shape, given in the drawing's coordinates, as a stroke of the canvas's own.
    private func appendShapeStroke(_ drawingShape: RecognizedShape, ink: PKInk, footprint: StrokeFootprint) {
        let shapeStroke = PencilShapes.shapeStroke(drawingShape, ink: ink, footprint: footprint)
        expect(.isMadeByCanvas)
        coverUntilRendered()
        drawing = PKDrawing(strokes: drawing.strokes + [evenHighlighterStroke(shapeStroke) ?? shapeStroke])
    }

    /// The footprint of a stroke drawn `width` points wide, for a tool that has not drawn one yet.
    private static func footprint(drawing width: CGFloat, inkType: PKInkingTool.InkType) -> StrokeFootprint {
        let size = PencilStrokeSampler.pointSize(forDrawnWidth: width, inkType: inkType)
        return StrokeFootprint(size: CGSize(width: size, height: size), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
    }

    /// Makes PencilKit drop the stroke it is drawing, as it does when a scroll takes over.
    /// Its recognizer stays off until the touch ends, so the rest of the touch draws nothing.
    private func discardStrokeBeingDrawn() {
        discardedStroke = DiscardedStroke(discardDate: currentDate(), liftDate: nil)
        guard drawingGestureRecognizer.state == .began || drawingGestureRecognizer.state == .changed else { return }
        drawingGestureRecognizer.isEnabled = false
        drawingSwitchedOffTime = ProcessInfo.processInfo.systemUptime
    }

    /// When the canvas itself switched PencilKit's drawing recognizer off; nil while it is on.
    private var drawingSwitchedOffTime: TimeInterval?

    private func resumeDrawing() {
        guard drawingSwitchedOffTime != nil else { return }
        drawingSwitchedOffTime = nil
        drawingGestureRecognizer.isEnabled = true
    }

    /// Turns drawing back on when the canvas switched it off for a held shape over
    /// `seconds` ago and the end of that touch never came, as when the canvas left the
    /// window mid-stroke: the page would otherwise never draw again. True when it did.
    func resumeDrawingLeftOff(forLongerThan seconds: TimeInterval) -> Bool {
        guard let drawingSwitchedOffTime, ProcessInfo.processInfo.systemUptime - drawingSwitchedOffTime >= seconds,
              !PencilActivity.isPencilTouching(at: PencilActivity.now) else { return false }
        heldShape = nil
        removeShapePreview()
        resumeDrawing()
        return true
    }

    /// How wide the tool's strokes draw in the drawing: its last stroke's footprint as PencilKit
    /// draws it, or its width before it has drawn one.
    private static func drawnWidth(of inkingTool: PKInkingTool) -> CGFloat {
        footprint(of: inkingTool).map { footprint in PencilStrokeSampler.drawnWidth(ofPointSize: footprint.size.width,
            inkType: inkingTool.inkType) } ?? inkingTool.width
    }

    /// Shows a shape, given in the canvas's own coordinates, in the ink's color; `width` is in the drawing's points.
    private func showShapePreview(_ shape: RecognizedShape, color: UIColor, width: CGFloat) {
        let outline = shape.outlinePoints(spacing: 3)
        guard let firstPoint = outline.first else { return }
        shapePreviewRemoval?.cancel()
        let path = CGMutablePath()
        path.move(to: firstPoint)
        for point in outline.dropFirst() { path.addLine(to: point) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shapePreviewLayer.path = path
        shapePreviewLayer.fillColor = nil
        // The color the canvas draws the ink in, which PencilKit adapts to a dark canvas.
        shapePreviewLayer.strokeColor = PKInkingTool.convertColor(color, from: .light, to: traitCollection.userInterfaceStyle).cgColor
        shapePreviewLayer.lineWidth = max(width * zoomScale, 1)
        shapePreviewLayer.lineCap = .round
        shapePreviewLayer.lineJoin = .round
        // Above PencilKit's own views, which hold the stroke being drawn.
        shapePreviewLayer.zPosition = 1
        if shapePreviewLayer.superlayer == nil { layer.addSublayer(shapePreviewLayer) }
        CATransaction.commit()
    }

    /// The wait for a kept shape to be drawn before its preview goes.
    private var shapePreviewRemoval: DispatchWorkItem?

    /// Takes the preview away once what took its place has had time to be drawn: PDFKit draws a page's new annotation some
    /// frames later, and without the preview the shape was gone for them.
    private func removeShapePreviewOnceItsShapeShows() {
        let removal = DispatchWorkItem { [weak self] in self?.removeShapePreview() }
        shapePreviewRemoval = removal
        CanvasRenderCover.run(removal, after: CanvasRenderCover.settleSeconds)
    }

    private func removeShapePreview() {
        shapePreviewRemoval?.cancel()
        shapePreviewRemoval = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shapePreviewLayer.removeFromSuperlayer()
        CATransaction.commit()
    }

    /// The color ink is shown in: the highlighter's for its invisible stand-in.
    private func shownColor(of ink: PKInk) -> UIColor {
        EvenHighlighter.isInvisible(ink) ? (evenHighlighterColor ?? EvenHighlighter.inkColor(for: ink.color.withAlphaComponent(1))) : ink.color
    }

    // MARK: Replacing the stroke just drawn without a gap

    /// Shows the drawing the stroke just drawn became, its shape, its even form or what its scribble erased. PencilKit
    /// draws a drawing it is given anew, and showed neither the stroke nor what replaced it
    /// for about 30 milliseconds (two to four frames, seen in simulator recordings). The
    /// canvas as it was stays over it until PencilKit has drawn the new drawing.
    func showReplacingStrokeJustDrawn(_ drawing: PKDrawing) {
        coverUntilRendered()
        showWithoutRecording(drawing)
    }

    /// The canvas as it was, shown in its place while PencilKit draws it again (`CanvasRenderCover`).
    private lazy var renderCover: CanvasRenderCover = {
        let cover = CanvasRenderCover(canvas: self)
        cover.makeOpaqueInkPicture = { [weak self] deliver in self?.drawOpaqueInkOnScreen(then: deliver) }
        return cover
    }()

    /// Lays a picture of the canvas as it is over it until PencilKit has drawn it again: before
    /// the canvas is given a whole new drawing, or a new size or zoom. `whenUncovered` runs once
    /// the canvas shows its own content again. `shownArea` is what of the page is on screen (`CanvasRenderCover.cover`).
    final func coverUntilRendered(showing shownArea: CGRect? = nil, whenUncovered: (@MainActor () -> Void)? = nil) {
        renderCover.cover(showing: shownArea, whenUncovered: whenUncovered)
        if renderCover.isCovering { hideEvenStroke() }
    }

    /// PencilKit has drawn the canvas's drawing (`PKCanvasViewDelegate.canvasViewDidFinishRendering`).
    func drawingDidFinishRendering() {
        renderCover.canvasDidFinishRendering()
    }

    var isCoveredWhileRendering: Bool { renderCover.isCovering }
    /// Whether a picture of the ink lies under the first stroke after a layout (`CanvasRenderCover`).
    var isUnderlaidWhileRendering: Bool { renderCover.isUnderlaying }
    /// Whether the picture of the opaque ink for the next stroke is drawn (`CanvasRenderCover`).
    var hasPictureForTheNextStroke: Bool { renderCover.hasPreparedUnderlay }

    /// The canvas was laid out at a new size, zoom or part of its page: covered until PencilKit has drawn it again,
    /// with a picture of the ink under its next stroke.
    /// Never over a stroke under way: the cover's mask would hide the stroke being drawn. `shownArea`, in the canvas's
    /// superview, is what of its page is on screen: a picture that does not hold it is not laid (`CanvasRenderCover`).
    final func laidOutAgain(showing shownArea: CGRect? = nil) {
        if drawingGestureRecognizer.numberOfTouches == 0, !drawing.strokes.isEmpty { coverUntilRendered(showing: shownArea) }
        renderCover.canvasWasLaidOutAgain()
    }

    // MARK: The even highlighter's stroke while it is drawn

    /// Shows the stroke the invisible stand-in is drawing as its even form, drawn by PencilKit
    /// (`EvenHighlighter.evenStroke(through:width:ink:)`): the stroke the lift keeps, so nothing
    /// changes then. Until 2026-11-16 it was a band of one flat color with square ends and hard
    /// edges, which became PencilKit's softer, rounded stroke at the lift (HUNT-356).
    private let evenStrokeLayer = CALayer()
    private var evenStrokePoints: [CGPoint] = []
    /// Whether PencilKit has begun drawing the stroke the layer shows: once it stops, as when
    /// palm rejection or a held shape takes the stroke back, the layer goes too.
    private var hasSeenEvenStrokeDrawn = false
    private var evenStrokeExpiry: DispatchWorkItem?

    private lazy var evenStrokeFollower: DrawnStrokeFollower = {
        let follower = DrawnStrokeFollower(target: nil, action: nil)
        follower.followsTouch = { [weak self] touch in
            guard let self, let inkingTool = self.tool as? PKInkingTool, EvenHighlighter.isInvisible(inkingTool.ink),
                  self.isDrawingEnabled, self.drawingGestureRecognizer.isEnabled else { return false }
            return self.drawingGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: touch.type.rawValue))
        }
        follower.strokeDidBegin = { [weak self] point in self?.beginEvenStroke(at: point) }
        follower.strokeDidMove = { [weak self] points, predictedPoints in self?.extendEvenStroke(with: points, predicted: predictedPoints) }
        follower.strokeDidEnd = { [weak self] wasCancelled in self?.endEvenStroke(wasCancelled: wasCancelled) }
        return follower
    }()

    /// For tests, which cannot send touches: shows the even stroke of a stroke being drawn through
    /// points in the canvas's own coordinates, as the stroke's touch would.
    func showEvenStrokeBeingDrawn(through points: [CGPoint]) {
        guard let firstPoint = points.first else { return }
        beginEvenStroke(at: firstPoint)
        evenStrokePoints += points.dropFirst()
        showEvenStroke(predicted: [])
    }

    var isShowingEvenStroke: Bool { evenStrokeLayer.superlayer != nil }

    private func beginEvenStroke(at point: CGPoint) {
        evenStrokeExpiry?.cancel()
        evenStrokePoints = [point]
        hasSeenEvenStrokeDrawn = false
        showEvenStroke(predicted: [])
    }

    private func extendEvenStroke(with points: [CGPoint], predicted predictedPoints: [CGPoint]) {
        guard !evenStrokePoints.isEmpty else { return }
        let drawingState = drawingGestureRecognizer.state
        if drawingState == .began || drawingState == .changed {
            hasSeenEvenStrokeDrawn = true
        } else if hasSeenEvenStrokeDrawn || !drawingGestureRecognizer.isEnabled {
            // PencilKit dropped the stroke.
            hideEvenStroke()
            return
        }
        evenStrokePoints += points
        showEvenStroke(predicted: predictedPoints)
    }

    private func endEvenStroke(wasCancelled: Bool) {
        guard !evenStrokePoints.isEmpty else { return }
        if wasCancelled {
            hideEvenStroke()
            return
        }
        // The stroke shown stays until the even stroke takes its place; should none arrive, as
        // when PencilKit discarded it, it goes.
        showEvenStroke(predicted: [])
        let expiry = DispatchWorkItem { [weak self] in self?.hideEvenStroke() }
        evenStrokeExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.strokeArrivalTime, execute: expiry)
    }

    private func showEvenStroke(predicted predictedPoints: [CGPoint]) {
        guard let inkingTool = tool as? PKInkingTool, !isShowingShapePreview, zoomScale > 0 else { return }
        // The points are the canvas's, the drawing's are the canvas's over its zoom.
        let drawingPoints = (evenStrokePoints + predictedPoints).map { point in CGPoint(x: point.x / zoomScale, y: point.y / zoomScale) }
        let ink = PKInk(.marker, color: shownColor(of: inkingTool.ink))
        guard let evenStroke = EvenHighlighter.evenStroke(through: drawingPoints, width: inkingTool.width, ink: ink) else { return }
        evenStrokePicturer.picture(EvenStrokePicturer.Request(stroke: evenStroke, zoomScale: zoomScale, displayScale: traitCollection.displayScale,
                                                               interfaceStyle: traitCollection.userInterfaceStyle))
    }

    /// Pictures the stroke being drawn away from the main thread, newest points first.
    private lazy var evenStrokePicturer = EvenStrokePicturer { [weak self] picture in self?.showEvenStroke(picture) }

    private func showEvenStroke(_ picture: EvenStrokePicturer.Picture) {
        // A held shape shows instead of the stroke until the Pencil moves on.
        guard !evenStrokePoints.isEmpty, !isShowingShapePreview else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        evenStrokeLayer.contents = picture.image
        evenStrokeLayer.frame = picture.frameOnCanvas
        // Under PencilKit's own views, as PencilKit draws a highlight: under the ink it
        // crosses, which stays as dark as it is.
        if evenStrokeLayer.superlayer == nil {
            if let topViewUnderInk { layer.insertSublayer(evenStrokeLayer, above: topViewUnderInk.layer) } else { layer.insertSublayer(evenStrokeLayer, at: 0) }
        }
        CATransaction.commit()
    }

    private func hideEvenStroke() {
        evenStrokePicturer.cancel()
        evenStrokeExpiry?.cancel()
        evenStrokeExpiry = nil
        evenStrokePoints = []
        removeEvenStrokeLayer()
    }

    private func removeEvenStrokeLayer() {
        guard evenStrokeLayer.superlayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        evenStrokeLayer.removeFromSuperlayer()
        CATransaction.commit()
    }
}

/// Invisible first responder that keeps the tool picker on screen while canvases come and
/// go. Its undo manager is the document's own history, so the picker's Undo and Redo, ⌘Z,
/// and the system undo gestures act on that document only.
///
/// PencilKit makes its lasso selection first responder. The selection is a text input, so
/// it would bring up the typing suggestions, and the picker's Undo and Redo would lose the
/// document's history while strokes are selected. The host takes first responder back; the
/// selection stays, and its menu and dragging work without it.
final class PencilToolPickerHostView: UIView {
    weak var documentUndoManager: UndoManager?
    /// The canvases this host serves, asked when it loses first responder.
    var canvases: () -> [HistoryCanvasView] = { [] }
    /// False while the owner wants the host to give up first responder, as when its document
    /// is no longer the one being worked in.
    var takesFirstResponderBackFromSelections = true

    override var canBecomeFirstResponder: Bool { true }
    override var undoManager: UndoManager? { documentUndoManager ?? super.undoManager }

    /// ⌘V on the page: pastes ink as ink and an image as a picture (`LassoPasteboard`); nil
    /// where nothing can be pasted.
    var pasteFromPasteboard: (() -> Void)?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) { return pasteFromPasteboard != nil && LassoPasteboard.hasContent }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        pasteFromPasteboard?()
    }
    /// The host never types; without this it would use the input view of a canvas around it.
    override var inputView: UIView? { nil }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let didResign = super.resignFirstResponder()
        // The next first responder is known only after this call returns.
        if didResign, takesFirstResponderBackFromSelections {
            DispatchQueue.main.async { [weak self] in self?.takeFirstResponderBackFromSelection() }
        }
        return didResign
    }

    /// Gives up first responder on the next turn of the main queue, for a view SwiftUI is taking down.
    /// A first responder change in the middle of SwiftUI's update makes it ask its views about focus,
    /// which left the app computing without end; the queued turn holds the host until then.
    func resignFirstResponderOnNextTurn() {
        DispatchQueue.main.async { self.resignFirstResponder() }
    }

    private func takeFirstResponderBackFromSelection() {
        guard takesFirstResponderBackFromSelections, window != nil, !isFirstResponder,
              canvases().contains(where: { canvas in canvas.containsFirstResponder }) else { return }
        becomeFirstResponder()
    }
}

/// Follows the floating palette for a canvas: gives it the palette's tool as
/// `toolForDrawing` makes it, in the same turn as the palette's choice changes, and the
/// palette's ruler. The canvas does not observe the palette itself: PencilKit would give
/// it the palette's tool as it is, without the even highlighter's stand-in, and gives it
/// again at moments no observer hears of (a canvas added as an observer takes it at once).
/// So the palette, like the fixed bar, puts the tool on the canvas only through
/// `toolForDrawing`, from the first stroke after a choice on.
@MainActor
private final class PaletteToolFollower: NSObject, PKToolPickerObserver {
    private weak var canvas: HistoryCanvasView?

    init(canvas: HistoryCanvasView) {
        self.canvas = canvas
    }

    func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
        canvas?.paletteToolWasChosen()
    }

    func toolPickerIsRulerActiveDidChange(_ toolPicker: PKToolPicker) {
        canvas?.isRulerActive = toolPicker.isRulerActive
    }
}
#endif
