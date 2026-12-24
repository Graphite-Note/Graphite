/**
 * File: DrawingReplayStrips.swift
 * -------------------------------
 * Layer: UI
 * Description: Shows a replay's writing over the canvas of the drawing editor, in strips that scroll and zoom with it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
#if canImport(UIKit)
import UIKit
import GraphiteApple
import GraphiteCore

/// The writing of a replay over the canvas of a drawing (`InkReplayDisplay`).
///
/// The canvas keeps its ink and goes on scrolling and zooming. PencilKit's ink cannot be hidden without taking it out of the
/// canvas, which the editor saves from, so each strip covers it: a strip lies over the ink with the same paper and pictures
/// and the replay's writing on them. It shows only once its first pictures are drawn, so ink is never missing, and a strip
/// without writing from the recording is not covered. Only the strips on screen and the ones beside them are kept.
@MainActor
final class DrawingReplayStrips: NSObject, InkReplayDisplay {
    /// The pictures are drawn again this long after the zoom last changed, not at every step of a pinch.
    private static let redrawDelayAfterZoom = Duration.milliseconds(250)
    /// Where writing scrolled to comes, as a share of the height above the player.
    private static let shareAboveWriting: CGFloat = 0.3
    /// What the player covers at the bottom, in points of the screen.
    private static let playerHeight = InkReplayPlayerBar.touchSide + 2 * InkReplayPlayerBar.margin + 8

    private weak var canvas: InfiniteCanvasView?
    private let ink: DrawingReplayInk
    private let actions: InkReplayDisplayActions
    private let clock: any ApplicationClock
    private let painter = InkReplayPainter()
    private let container = InkReplayContainerView(frame: .zero)
    private var strips: [Int: ReplayedStrip] = [:]
    private var seconds = 0.0
    private var drawnPixelsPerPoint: CGFloat
    private var redrawAfterZoom: Task<Void, Never>?

    private struct ReplayedStrip {
        /// Reads the strip's ink; nil once read.
        var reading: Task<Void, Never>?
        /// Nil while its ink is read, and for a strip without writing from the recording.
        var view: DrawingReplayStripView?
    }

    init(canvas: InfiniteCanvasView, ink: DrawingReplayInk, actions: InkReplayDisplayActions, clock: any ApplicationClock = LiveApplicationClock()) {
        self.canvas = canvas
        self.ink = ink
        self.actions = actions
        self.clock = clock
        drawnPixelsPerPoint = Self.screenPixelsPerPoint(of: canvas)
        super.init()
        canvas.isReplaying = true
        canvas.addSubview(container)
        canvas.panGestureRecognizer.addTarget(self, action: #selector(personMovedCanvas(_:)))
        canvas.pinchGestureRecognizer?.addTarget(self, action: #selector(personMovedCanvas(_:)))
        canvas.layoutDidChange = { [weak self] in self?.showStripsInView() }
        showStripsInView()
    }

    /// The views of the strips being replayed, from the top, which a test asks.
    var shownStripViews: [Int: DrawingReplayStripView] { strips.compactMapValues(\.view) }

    // MARK: InkReplayDisplay

    func show(seconds newSeconds: Double) {
        seconds = newSeconds
        for strip in strips.values { strip.view?.pageView.show(seconds: newSeconds) }
    }

    func bringIntoView(pageAt partIndex: Int) {
        guard let canvas, ink.parts.indices.contains(partIndex) else { return }
        let zoomScale = canvas.zoomScale, region = ink.parts[partIndex].region
        let writing = CGRect(x: region.minX * zoomScale, y: region.minY * zoomScale, width: region.width * zoomScale, height: region.height * zoomScale)
        let limits = canvas.adjustedContentInset
        let seen = canvas.bounds.inset(by: UIEdgeInsets(top: limits.top, left: limits.left, bottom: limits.bottom + Self.playerHeight, right: limits.right))
        guard let offset = Self.offset(toSee: writing, in: seen) else { return }
        let highestOffset = max(canvas.contentSize.height + limits.bottom - canvas.bounds.height, -limits.top)
        let furthestOffset = max(canvas.contentSize.width + limits.right - canvas.bounds.width, -limits.left)
        canvas.setContentOffset(CGPoint(x: min(max(canvas.contentOffset.x + offset.x, -limits.left), furthestOffset),
                                        y: min(max(canvas.contentOffset.y + offset.y, -limits.top), highestOffset)),
                                animated: !GraphiteMotion.isReduced)
    }

    /// How far the canvas scrolls so `writing` is seen in `seen`; nil when it is, or when as much of it as fits is.
    static func offset(toSee writing: CGRect, in seen: CGRect) -> CGPoint? {
        let shown = writing.intersection(seen)
        let isHighEnough = !shown.isNull && shown.height >= min(writing.height, seen.height) - 1
        let isWideEnough = !shown.isNull && shown.width >= min(writing.width, seen.width) - 1
        guard !isHighEnough || !isWideEnough else { return nil }
        let isTallerThanRoom = writing.height > seen.height * (1 - shareAboveWriting)
        return CGPoint(x: isWideEnough ? 0 : (writing.width > seen.width ? writing.minX - seen.minX : writing.midX - seen.midX),
                       y: isHighEnough ? 0 : writing.minY - seen.minY - (isTallerThanRoom ? 0 : seen.height * shareAboveWriting))
    }

    func stop() {
        redrawAfterZoom?.cancel()
        for strip in Array(strips.keys) { letGo(of: strip) }
        container.removeFromSuperview()
        guard let canvas else { return }
        canvas.layoutDidChange = nil
        canvas.panGestureRecognizer.removeTarget(self, action: #selector(personMovedCanvas(_:)))
        canvas.pinchGestureRecognizer?.removeTarget(self, action: #selector(personMovedCanvas(_:)))
        canvas.isReplaying = false
    }

    @objc private func personMovedCanvas(_ recognizer: UIGestureRecognizer) {
        if recognizer.state == .began { actions.personScrolled() }
    }

    // MARK: Strips

    /// Runs at every step of a scroll and a zoom.
    private func showStripsInView() {
        guard let canvas, canvas.bounds.height > 0, canvas.zoomScale > 0 else { return }
        let contentFrame = CGRect(origin: .zero, size: canvas.contentSize)
        if container.frame != contentFrame { container.frame = contentFrame }
        let inView = ink.strips(in: canvas.visibleDrawingRegion)
        let wanted = max(0, inView.lowerBound - 1)...(inView.upperBound + 1)
        for strip in strips.keys where !wanted.contains(strip) { letGo(of: strip) }
        for strip in wanted where strips[strip] == nil { read(strip) }
        for (strip, replayedStrip) in strips { if let view = replayedStrip.view { place(view, ofStrip: strip, on: canvas) } }
        redrawIfZoomed(canvas)
    }

    private func read(_ strip: Int) {
        let reading = Task { [weak self, ink] in
            let stripInk = await Task.detached(priority: .userInitiated) { ink.ink(ofStrip: strip) }.value
            guard !Task.isCancelled, let self else { return }
            self.strips[strip]?.reading = nil
            guard let stripInk, let canvas = self.canvas else { return }
            let view = DrawingReplayStripView(ink: stripInk, painter: self.painter, underInk: canvas.contentUnderInk(in: ink.region(ofStrip: strip)),
                                              strokeWasChosen: self.actions.strokeWasChosen)
            self.strips[strip]?.view = view
            self.container.addSubview(view)
            self.place(view, ofStrip: strip, on: canvas)
            view.pageView.show(seconds: self.seconds, at: Self.screenPixelsPerPoint(of: canvas))
        }
        strips[strip] = ReplayedStrip(reading: reading, view: nil)
    }

    private func letGo(of strip: Int) {
        guard let replayedStrip = strips.removeValue(forKey: strip) else { return }
        replayedStrip.reading?.cancel()
        replayedStrip.view?.pageView.stop()
        replayedStrip.view?.removeFromSuperview()
    }

    private func place(_ view: DrawingReplayStripView, ofStrip strip: Int, on canvas: InfiniteCanvasView) {
        // Edges on whole pixels, the same for both strips at an edge: no line of ink from under them shows between them.
        let region = ink.region(ofStrip: strip), pixelsPerPoint = max(1, canvas.traitCollection.displayScale)
        func edge(_ length: CGFloat) -> CGFloat { (length * canvas.zoomScale * pixelsPerPoint).rounded() / pixelsPerPoint }
        view.place(at: CGRect(x: 0, y: edge(region.minY), width: edge(region.maxX), height: edge(region.maxY) - edge(region.minY)),
                   seenIn: canvas.bounds, zoomScale: canvas.zoomScale)
    }

    // MARK: Zoom

    private static func screenPixelsPerPoint(of canvas: InfiniteCanvasView) -> CGFloat { canvas.zoomScale * canvas.traitCollection.displayScale }

    private func redrawIfZoomed(_ canvas: InfiniteCanvasView) {
        let pixelsPerPoint = Self.screenPixelsPerPoint(of: canvas)
        guard pixelsPerPoint != drawnPixelsPerPoint else { return }
        drawnPixelsPerPoint = pixelsPerPoint
        redrawAfterZoom?.cancel()
        redrawAfterZoom = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.redrawDelayAfterZoom) } catch { return }
            guard let self else { return }
            for strip in self.strips.values { strip.view?.pageView.show(seconds: self.seconds, at: pixelsPerPoint) }
        }
    }
}

/// What a strip of a drawing shows under its ink, as the canvas shows it.
struct DrawingContentUnderInk {
    struct Picture {
        let image: UIImage
        /// In the drawing's points, before it is turned about its middle.
        let frame: CGRect
        let rotationRadians: Double
    }

    /// A paper view like the canvas's.
    let paperView: DrawingPaperView
    /// The lowest first.
    let pictures: [Picture]
}

/// One strip of a replayed drawing: the paper, the pictures and the replay's writing, over the canvas's own.
final class DrawingReplayStripView: UIView {
    /// The strip's writing.
    let pageView: InkReplayPageView
    private let paperView: DrawingPaperView
    private let pictureViews: [(view: UIImageView, frame: CGRect, rotationRadians: Double)]
    private let topOfStrip: CGFloat

    init(ink: InkReplayPageInk, painter: InkReplayPainter, underInk: (region: CGRect, content: DrawingContentUnderInk), strokeWasChosen: @escaping (Double) -> Void) {
        paperView = underInk.content.paperView
        topOfStrip = underInk.region.minY
        pictureViews = underInk.content.pictures.map { picture in
            let pictureView = UIImageView(image: picture.image)
            pictureView.contentMode = .scaleToFill
            pictureView.layer.minificationFilter = .trilinear
            return (pictureView, picture.frame, picture.rotationRadians)
        }
        var showStrip: () -> Void = {}
        pageView = InkReplayPageView(ink: ink, painter: painter, strokeWasChosen: strokeWasChosen, whenShown: { showStrip() })
        super.init(frame: .zero)
        showStrip = { [weak self] in self?.isHidden = false }
        isHidden = true
        clipsToBounds = true
        backgroundColor = .white
        addSubview(paperView)
        for picture in pictureViews { addSubview(picture.view) }
        addSubview(pageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("DrawingReplayStripView is created in code.") }

    /// - Parameters:
    ///   - shownFrame: The strip in the canvas's content.
    ///   - seen: What of the content is on screen; the paper is drawn there only.
    func place(at shownFrame: CGRect, seenIn seen: CGRect, zoomScale: CGFloat) {
        if frame != shownFrame { frame = shownFrame }
        let paperFrame = seen.intersection(shownFrame)
        if !paperFrame.isNull, zoomScale > 0 {
            paperView.frame = paperFrame.offsetBy(dx: -shownFrame.minX, dy: -shownFrame.minY)
            paperView.drawingRegion = CGRect(x: paperFrame.minX / zoomScale, y: paperFrame.minY / zoomScale,
                                             width: paperFrame.width / zoomScale, height: paperFrame.height / zoomScale)
        }
        for picture in pictureViews {
            picture.view.transform = CGAffineTransform(rotationAngle: picture.rotationRadians)
            picture.view.bounds = CGRect(x: 0, y: 0, width: picture.frame.width * zoomScale, height: picture.frame.height * zoomScale)
            picture.view.center = CGPoint(x: picture.frame.midX * zoomScale, y: (picture.frame.midY - topOfStrip) * zoomScale)
        }
        pageView.place(at: bounds, rotation: 0)
    }

    /// Only the writing takes touches; the canvas scrolls and zooms everywhere else.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let touchedView = super.hitTest(point, with: event)
        return touchedView === self ? nil : touchedView
    }
}
#endif
