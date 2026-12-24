/**
 * File: InkReplayPageView.swift
 * -----------------------------
 * Layer: UI
 * Description: One page of a replay, or one strip of a drawing: its writing dimmed, and over it the writing made by the recording's time.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import PDFKit
import GraphiteCore
import GraphiteApple

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Covers a page's ink during a replay with pictures of it: all of it dimmed, over that the writing made by now as one
/// picture, and small pictures of the strokes that came since (`InkReplayPageStep`). A stroke that is there is not drawn
/// again as more come; every picture is drawn away from the main actor.
///
/// Its layers hold the page before its turn, in the page's points; a zoom or a turn only changes their transform.
@MainActor
final class InkReplayPageView: GraphitePlatformView {
    private static let dimmedOpacity: Float = 0.25
    private static let appearanceSeconds = 0.2
    /// A change of zoom smaller than this, as a fraction, does not draw the pictures again.
    private static let smallestScaleChange: CGFloat = 0.02
    /// How near to a stroke a tap or a click chooses it, in points on screen.
    #if canImport(UIKit)
    private static let touchTolerance: CGFloat = 14
    #else
    private static let touchTolerance: CGFloat = 6
    #endif

    let ink: InkReplayPageInk
    private let painter: InkReplayPainter
    private let strokeWasChosen: (Double) -> Void
    /// Called once, when the page's first pictures show: its own ink hides then.
    private let whenShown: () -> Void

    private let pageLayer = CALayer()
    private let dimmedLayer = CALayer()
    private let writtenLayer = CALayer()
    private var addedLayers: [CALayer] = []
    private var rotation = 0
    private var shownScale: CGFloat = 1

    private var drawing: Task<Void, Never>?
    private var screenPixelsPerPoint: CGFloat = 1
    private var drawnWritingScale: CGFloat = 0
    private var drawnDimmedScale: CGFloat = 0
    private var hasShown = false
    private(set) var shownCount = 0
    private(set) var wantedCount = 0

    init(ink: InkReplayPageInk, painter: InkReplayPainter, strokeWasChosen: @escaping (Double) -> Void, whenShown: @escaping () -> Void) {
        self.ink = ink
        self.painter = painter
        self.strokeWasChosen = strokeWasChosen
        self.whenShown = whenShown
        super.init(frame: .zero)
        #if canImport(UIKit)
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        layer.addSublayer(pageLayer)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pageWasTapped(_:))))
        #else
        wantsLayer = true
        setAccessibilityElement(false)
        layer?.addSublayer(pageLayer)
        #endif
        pageLayer.bounds = CGRect(origin: .zero, size: ink.pageSize)
        pageLayer.isHidden = true
        dimmedLayer.opacity = Self.dimmedOpacity
        for wholeLayer in [dimmedLayer, writtenLayer] {
            wholeLayer.frame = pageLayer.bounds
            pageLayer.addSublayer(wholeLayer)
        }
    }

    required init?(coder: NSCoder) { nil }

    /// The pictures over the whole one, which a test asks.
    var addedPictureCount: Int { addedLayers.count }
    /// Whether the page's pictures show, which a test asks.
    var isShowingWriting: Bool { hasShown }
    /// Whether every picture asked for is drawn, which a test waits for.
    var isSettled: Bool { drawing == nil && hasShown && shownCount == wantedCount }

    // MARK: Placing

    /// Lays the page's pictures over the page as shown: `shownFrame` in the superview, turned clockwise by `rotation` degrees.
    func place(at shownFrame: CGRect, rotation: Int) {
        self.rotation = rotation
        if frame != shownFrame { frame = shownFrame }
        let shownWidth = rotation % 180 == 0 ? shownFrame.width : shownFrame.height
        shownScale = shownWidth / max(1, ink.pageSize.width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pageLayer.position = CGPoint(x: shownFrame.width / 2, y: shownFrame.height / 2)
        pageLayer.setAffineTransform(CGAffineTransform(rotationAngle: Self.layerAngle(of: rotation)).scaledBy(x: shownScale, y: shownScale))
        CATransaction.commit()
    }

    /// A clockwise turn, as PDF counts it, as an angle of a layer: the Mac's have their origin at the bottom.
    private static func layerAngle(of rotation: Int) -> CGFloat {
        let angle = CGFloat(rotation) * .pi / 180
        #if canImport(UIKit)
        return angle
        #else
        return -angle
        #endif
    }

    /// A rectangle in the page's points from its top-left corner, in the page layer's points.
    private func layerFrame(of region: CGRect) -> CGRect {
        #if canImport(UIKit)
        region
        #else
        CGRect(x: region.minX, y: ink.pageSize.height - region.maxY, width: region.width, height: region.height)
        #endif
    }

    /// Where a point of this view is on the page, in its points from the top-left corner before the page is turned.
    func pagePoint(at viewPoint: CGPoint) -> CGPoint {
        #if canImport(UIKit)
        layer.convert(viewPoint, to: pageLayer)
        #else
        let point = layer?.convert(viewPoint, to: pageLayer) ?? .zero
        return CGPoint(x: point.x, y: ink.pageSize.height - point.y)
        #endif
    }

    // MARK: Drawing

    /// Shows the writing made by `seconds`; nothing is drawn while no stroke comes.
    func show(seconds: Double) {
        wantedCount = ink.times.writtenCount(at: seconds)
        drawNext()
    }

    /// Shows the writing made by `seconds`, drawn for the pixels a point of the page now has on the screen, as after a zoom.
    func show(seconds: Double, at screenPixelsPerPoint: CGFloat) {
        self.screenPixelsPerPoint = screenPixelsPerPoint
        show(seconds: seconds)
    }

    /// Cancels what is being drawn, before the view goes.
    func stop() {
        drawing?.cancel()
        drawing = nil
    }

    private var writingScale: CGFloat {
        InkReplayPainter.pixelsPerPoint(shownAt: screenPixelsPerPoint, pageSize: ink.pageSize, maximumPixelCount: InkReplayPainter.maximumPixelCount)
    }

    private var dimmedScale: CGFloat {
        InkReplayPainter.pixelsPerPoint(shownAt: screenPixelsPerPoint, pageSize: ink.pageSize, maximumPixelCount: InkReplayPainter.maximumDimmedPixelCount)
    }

    private static func isAnotherScale(_ scale: CGFloat, than drawnScale: CGFloat) -> Bool {
        abs(scale - drawnScale) > drawnScale * smallestScaleChange
    }

    /// One picture at a time: what came meanwhile is drawn when it is there.
    private func drawNext() {
        guard drawing == nil else { return }
        let step = Self.isAnotherScale(writingScale, than: drawnWritingScale)
            ? .drawWhole : InkReplayPageStep(shownCount: shownCount, wantedCount: wantedCount, addedPictureCount: addedLayers.count)
        switch step {
        case .nothing: return
        case .drawWhole: drawWhole()
        case .add(let writingOrderRange): add(writingOrderRange)
        }
    }

    private func drawWhole() {
        let count = wantedCount, writingScale = writingScale, dimmedScale = dimmedScale
        let drawsDimmed = Self.isAnotherScale(dimmedScale, than: drawnDimmedScale)
        let page = CGRect(origin: .zero, size: ink.pageSize)
        drawing = Task { [weak self, ink, painter] in
            let dimmedPicture = drawsDimmed
                ? await painter.picture(of: ink, strokeIndices: ink.times.strokeIndicesInWritingOrder.sorted(), region: page, pixelsPerPoint: dimmedScale) : nil
            let writtenPicture = await painter.picture(of: ink, strokeIndices: ink.times.strokeIndices(whenWritten: count), region: page,
                                                       pixelsPerPoint: writingScale)
            guard !Task.isCancelled, let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if drawsDimmed {
                self.dimmedLayer.contents = dimmedPicture
                self.drawnDimmedScale = dimmedScale
            }
            self.writtenLayer.contents = writtenPicture
            for addedLayer in self.addedLayers { addedLayer.removeFromSuperlayer() }
            self.addedLayers.removeAll()
            self.drawnWritingScale = writingScale
            if !self.hasShown {
                self.hasShown = true
                self.pageLayer.isHidden = false
                self.whenShown()
            }
            CATransaction.commit()
            self.finishDrawing(count: count)
        }
    }

    private func add(_ writingOrderRange: Range<Int>) {
        // In drawing order, so a stroke over another stays over it within the picture.
        let strokeIndices = ink.times.strokeIndicesInWritingOrder[writingOrderRange].sorted()
        let page = CGRect(origin: .zero, size: ink.pageSize)
        let region = strokeIndices.reduce(CGRect.null) { covered, strokeIndex in covered.union(ink.strokeBounds[strokeIndex]) }
            .insetBy(dx: -1, dy: -1).integral.intersection(page)
        let pixelsPerPoint = drawnWritingScale
        drawing = Task { [weak self, ink, painter] in
            let picture = region.isNull ? nil : await painter.picture(of: ink, strokeIndices: strokeIndices, region: region, pixelsPerPoint: pixelsPerPoint)
            guard !Task.isCancelled, let self else { return }
            if let picture { self.addPicture(picture, over: region) }
            self.finishDrawing(count: writingOrderRange.upperBound)
        }
    }

    private func addPicture(_ picture: CGImage, over region: CGRect) {
        let addedLayer = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        addedLayer.contents = picture
        addedLayer.frame = layerFrame(of: region)
        pageLayer.addSublayer(addedLayer)
        CATransaction.commit()
        addedLayers.append(addedLayer)
        guard !GraphiteMotion.isReduced else { return }
        let appearing = CABasicAnimation(keyPath: "opacity")
        appearing.fromValue = 0
        appearing.toValue = 1
        appearing.duration = Self.appearanceSeconds
        addedLayer.add(appearing, forKey: nil)
    }

    private func finishDrawing(count: Int) {
        drawing = nil
        shownCount = count
        drawNext()
    }

    // MARK: Choosing a stroke

    private func seconds(ofWritingAt viewPoint: CGPoint) -> Double? {
        guard hasShown else { return nil }
        return ink.secondsOfWriting(near: pagePoint(at: viewPoint), tolerance: Self.touchTolerance / max(0.01, shownScale))
    }

    // Everywhere but at the writing, touches and clicks are the page's: scrolling, links and text.
    #if canImport(UIKit)
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && seconds(ofWritingAt: point) != nil
    }

    @objc private func pageWasTapped(_ recognizer: UITapGestureRecognizer) {
        if let seconds = seconds(ofWritingAt: recognizer.location(in: self)) { strokeWasChosen(seconds) }
    }
    #else
    override func hitTest(_ point: NSPoint) -> NSView? {
        let viewPoint = convert(point, from: superview)
        return bounds.contains(viewPoint) && seconds(ofWritingAt: viewPoint) != nil ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        if let seconds = seconds(ofWritingAt: convert(event.locationInWindow, from: nil)) { strokeWasChosen(seconds) }
    }
    #endif
}
