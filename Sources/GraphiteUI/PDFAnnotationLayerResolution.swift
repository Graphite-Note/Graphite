/**
 * File: PDFAnnotationLayerResolution.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Keeps the layers PDFKit draws a PDF's annotations into (pictures, ink, text
 *              boxes) at the screen's resolution, within a memory bound, on the Mac and the iPad.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 28/12/2026
 */
import PDFKit
import SwiftUI
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Keeps the layers PDFKit draws a PDF's annotations into at the screen's resolution.
///
/// PDFKit draws the page itself in tiles at the screen's pixels per page point (zoom times the
/// screen's scale), but each annotation (a placed picture, every ink stroke, a text box, a
/// highlight) into a layer of its own, a `PDFPageLayerAnnotationEffect`, which it leaves at a
/// `contentsScale` of 1: one pixel per page point at any zoom, and magnified by a transform
/// while zooming. At fit width on a Retina screen that is a third of the screen's pixels, so
/// pictures and ink were soft while the page's own text was sharp, and Preview showed the
/// same file sharp (HUNT-314 on the Mac, measured in `MacPDFAnnotationSharpnessTests`;
/// HUNT-320 on the iPad, whose PDFKit has the same class, measured in
/// `PDFPageSharpnessHostedTests`). The file is not involved: its pictures keep their pixels
/// and its ink is vector outlines.
///
/// This sets those layers' `contentsScale` to the screen's pixels per point of each layer, so
/// PDFKit draws each annotation again from the file at that resolution. It looks only at the
/// pages PDFKit has made views for and only for about a second after something that changes
/// them: the zoom, a scroll, the pages shown, the window's screen, the end of a pinch or an
/// edit of the document; PDFKit makes the layers of a page a few frames after such a change.
/// Nothing is done during a pinch; the layers are drawn again when it ends, as PDFKit draws
/// its tiles again. All the layers together hold at most `maximumPixelCount` pixels: when
/// zoomed in so far that they would hold more, every one is drawn at the same fraction of its
/// screen's resolution, never below PDFKit's own one pixel per point (invariant P-17).
///
/// Each look draws layers again for at most `drawingTimePerLook`, those on screen first, and the
/// looks go on until every layer is done. A page of handwriting holds hundreds of strokes, each a
/// layer of its own on the Mac: drawn all at once, the strokes of the pages PDFKit had made views
/// for held the main thread for a fifth of a second and more whenever a handwritten PDF came into
/// view in a note, and the note stopped scrolling (the recording of 2026-11-15, a homework
/// note of seven PDFs with about 2,600 strokes each). The ink now sharpens over a few frames, as
/// PDFKit's own tiles do, and the scrolling goes on.
///
/// On the iPad PDFKit makes these layers draw asynchronously: Core Animation records the drawing
/// and renders it itself. A placed picture is drawn by Core Graphics instead, as `PDFPage.draw`
/// draws it: on the physical iPad the recorded drawing showed a 4,000-pixel picture at twice fit
/// (7.91 pixels per point) softer than PDFKit's own one pixel per point, edges 18.9 pixels
/// against 1.3 for `PDFPage.draw`, while the same layer at 10 pixels per point was sharp; the
/// simulator showed every zoom sharp both ways. `PDFPageSharpnessHostedTests` measures both.
///
/// The layers are found by PDFKit's class name, which is not public: should PDFKit rename the
/// class, annotations are drawn as PDFKit draws them, and the tests above fail.
@MainActor
final class PDFAnnotationLayerResolution: NSObject {
    static let annotationLayerClassName = "PDFPageLayerAnnotationEffect"
    /// Bound on the pixels of all the annotation layers of the pages PDFKit has views for:
    /// 96 MB at four bytes a pixel. Fit width on a Retina screen takes about 5 megapixels for
    /// a page whose annotations cover all of it.
    static let maximumPixelCount = 24 * 1_048_576
    /// The longest side of a layer Core Animation keeps as one surface.
    static let maximumLayerSidePixels: CGFloat = 16_384
    /// A change of resolution smaller than this fraction is not worth drawing an annotation again.
    private static let resolutionTolerance: CGFloat = 0.02
    /// How often the layers are looked at after a change, and how many times: for about a
    /// second, since PDFKit makes the layers of an edited or newly shown page a few frames
    /// after the change.
    private static let lookInterval: TimeInterval = 1.0 / 30
    private static let looksAfterAChange = 30
    /// The main thread's time one look may spend drawing layers again: a part of a frame at 120 Hz.
    static let drawingTimePerLook = Duration.milliseconds(4)
    /// Looks go on while layers are left to draw, for at most this many after a change (ten seconds),
    /// in case PDFKit puts a layer back to its own resolution each time.
    private static let maximumLooksAfterAChange = 300

    private static let annotationLayerClass: AnyClass? = NSClassFromString(annotationLayerClassName)

    private weak var view: PDFView?
    /// The edits of the document shown (`PDFSession.changeVersion`), read under observation.
    private let contentChangeCount: () -> Int
    /// Times each look's drawing.
    private let clock: any ApplicationClock
    private var lookTimer: Timer?
    private var looksLeft = 0
    private var looksSinceAChange = 0
    /// Whether the last look ran out of drawing time before every layer was at its resolution.
    private var hasLayersLeftToDraw = false
    private var isStarted = false
    #if canImport(UIKit)
    private var scrollOffsetObservation: NSKeyValueObservation?
    private weak var observedPinchRecognizer: UIGestureRecognizer?
    #else
    private var isMagnifying = false
    #endif

    init(view: PDFView, clock: any ApplicationClock = LiveApplicationClock(), contentChangeCount: @escaping () -> Int) {
        self.view = view
        self.clock = clock
        self.contentChangeCount = contentChangeCount
        super.init()
    }

    /// Starts keeping the layers sharp while the view is in a window.
    func start() {
        guard !isStarted, Self.annotationLayerClass != nil, let view, view.window != nil else { return }
        isStarted = true
        let center = NotificationCenter.default
        for name in [Notification.Name.PDFViewScaleChanged, .PDFViewVisiblePagesChanged, .PDFViewPageChanged, .PDFViewDocumentChanged] {
            center.addObserver(self, selector: #selector(somethingShownChanged), name: name, object: view)
        }
        #if canImport(UIKit)
        if let scrollView = pagesScrollView {
            // Key-value observation of the offset reports on the thread that changed it, the
            // main thread for a scroll view; the look itself is made on the main actor.
            scrollOffsetObservation = scrollView.observe(\.contentOffset) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.somethingShownChanged() }
            }
            if let pinchRecognizer = scrollView.pinchGestureRecognizer {
                pinchRecognizer.addTarget(self, action: #selector(pinchChanged(_:)))
                observedPinchRecognizer = pinchRecognizer
            }
        }
        #else
        center.addObserver(self, selector: #selector(somethingShownChanged), name: NSWindow.didChangeBackingPropertiesNotification, object: view.window)
        if let scrollView = view.subviews.lazy.compactMap({ subview in subview as? NSScrollView }).first {
            center.addObserver(self, selector: #selector(magnificationBegan), name: NSScrollView.willStartLiveMagnifyNotification, object: scrollView)
            center.addObserver(self, selector: #selector(magnificationEnded), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
            scrollView.contentView.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(somethingShownChanged), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        }
        #endif
        observeContentChanges()
        somethingShownChanged()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        NotificationCenter.default.removeObserver(self)
        lookTimer?.invalidate()
        lookTimer = nil
        looksLeft = 0
        hasLayersLeftToDraw = false
        #if canImport(UIKit)
        scrollOffsetObservation = nil
        observedPinchRecognizer?.removeTarget(self, action: #selector(pinchChanged(_:)))
        observedPinchRecognizer = nil
        #else
        isMagnifying = false
        #endif
    }

    /// Looks at the layers now and for about a second.
    @objc func somethingShownChanged() {
        guard isStarted else { return }
        looksLeft = Self.looksAfterAChange
        looksSinceAChange = 0
        if lookTimer == nil {
            // A timer rather than a display link, which a window that is not on a screen never runs.
            let timer = Timer(timeInterval: Self.lookInterval, target: self, selector: #selector(lookAgain), userInfo: nil, repeats: true)
            timer.tolerance = Self.lookInterval / 2
            RunLoop.main.add(timer, forMode: .common)
            lookTimer = timer
        }
        update()
    }

    #if canImport(UIKit)
    /// A pinch's end is looked at, as its steps are not: PDFKit draws its tiles again then.
    @objc private func pinchChanged(_ recognizer: UIGestureRecognizer) {
        if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed { somethingShownChanged() }
    }

    /// The scroll view PDFKit scrolls and zooms the pages in: the nearest around its document view.
    private var pagesScrollView: UIScrollView? {
        var ancestor = view?.documentView?.superview
        while let candidate = ancestor {
            if let scrollView = candidate as? UIScrollView { return scrollView }
            ancestor = candidate.superview
        }
        return nil
    }

    /// Whether a pinch is under way or its zoom bounces back: PDFKit magnifies its layers then.
    private var isMagnifying: Bool {
        guard let scrollView = pagesScrollView else { return false }
        let pinchState = scrollView.pinchGestureRecognizer?.state
        return scrollView.isZooming || scrollView.isZoomBouncing || pinchState == .began || pinchState == .changed
    }
    #else
    @objc private func magnificationBegan() { isMagnifying = true }

    @objc private func magnificationEnded() {
        isMagnifying = false
        somethingShownChanged()
    }
    #endif

    @objc private func lookAgain() {
        update()
        looksLeft -= 1
        looksSinceAChange += 1
        if (looksLeft <= 0 && !hasLayersLeftToDraw) || looksSinceAChange >= Self.maximumLooksAfterAChange {
            lookTimer?.invalidate()
            lookTimer = nil
        }
    }

    /// An edit adds or replaces annotations, whose new layers PDFKit makes at one pixel a point.
    private func observeContentChanges() {
        withObservationTracking {
            _ = contentChangeCount()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                self.somethingShownChanged()
                self.observeContentChanges()
            }
        }
    }

    /// Sets the resolution of the annotation layers of the pages shown to the screen's pixels
    /// per point, within the bound, for at most `drawingTimePerLook`, those on screen first; a layer
    /// already there is left alone.
    func update() {
        hasLayersLeftToDraw = false
        guard !isMagnifying, let view, let window = view.window, let documentLayer = view.documentView?.layer,
              let annotationLayerClass = Self.annotationLayerClass else { return }
        let annotationLayers = Self.annotationLayers(under: documentLayer, annotationLayerClass: annotationLayerClass)
        guard !annotationLayers.isEmpty else { return }
        #if canImport(UIKit)
        let screenScale = view.traitCollection.displayScale
        let wantedScales = annotationLayers.map { layer in Self.screenPixelsPerPoint(of: layer, in: window.layer, screenScale: screenScale) }
        #else
        let screenPixelsPerPoint = view.scaleFactor * window.backingScaleFactor
        let wantedScales = annotationLayers.map { _ in screenPixelsPerPoint }
        #endif
        let targets = Self.boundedScales(forLayerSizes: annotationLayers.map(\.bounds.size), wantedScales: wantedScales)
        let layersToDraw = zip(annotationLayers, targets).filter { layer, target in
            abs(layer.contentsScale - target) > target * Self.resolutionTolerance || Self.isBlurredPicture(layer)
        }
        guard !layersToDraw.isEmpty else { return }
        var layersOnScreen: [(CALayer, CGFloat)] = []
        var layersOffScreen: [(CALayer, CGFloat)] = []
        for (layer, target) in layersToDraw {
            #if canImport(UIKit)
            let isOnScreen = Self.isOnScreen(layer, in: window)
            #else
            let isOnScreen = Self.isOnScreen(layer, in: view)
            #endif
            if isOnScreen { layersOnScreen.append((layer, target)) } else { layersOffScreen.append((layer, target)) }
        }
        let layersOnScreenFirst = layersOnScreen + layersOffScreen
        let lookStart = clock.now
        let drawnCount = Self.draw(layersOnScreenFirst) { clock.now - lookStart < Self.drawingTimePerLook }
        hasLayersLeftToDraw = drawnCount < layersOnScreenFirst.count
    }

    /// Draws each layer again at its scale, in order, while `hasTimeLeft` says so, and returns how
    /// many it drew. The first is always drawn, so every look moves on however slow a layer is.
    static func draw(_ layersAndScales: [(CALayer, CGFloat)], whileTimeIsLeft hasTimeLeft: () -> Bool) -> Int {
        CATransaction.begin()
        // No fade from the old pixels to the new ones.
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var drawnCount = 0
        for (layer, scale) in layersAndScales {
            if drawnCount > 0, !hasTimeLeft() { break }
            layer.contentsScale = scale
            if isBlurredPicture(layer) { layer.drawsAsynchronously = false }
            // Drawn here rather than when Core Animation commits, so the time it takes is counted.
            layer.setNeedsDisplay()
            layer.displayIfNeeded()
            drawnCount += 1
        }
        return drawnCount
    }

    /// Whether the layer is a picture's that Core Animation draws, softer than Core Graphics does. PDFKit of iOS 26 gives its
    /// layers the screen's resolution, so that this may be all there is to change.
    private static func isBlurredPicture(_ layer: CALayer) -> Bool {
        #if canImport(UIKit)
        layer.drawsAsynchronously && showsAPicture(layer)
        #else
        false
        #endif
    }

    #if canImport(UIKit)
    /// Whether any of the layer is in its window's bounds.
    private static func isOnScreen(_ layer: CALayer, in window: UIWindow) -> Bool {
        layer.convert(layer.bounds, to: window.layer).intersects(window.layer.bounds)
    }
    #else
    /// Whether any of the layer is in the part of the PDF view that is shown, which for an embed
    /// in a note is the part the note's scrolling leaves in view.
    private static func isOnScreen(_ layer: CALayer, in view: PDFView) -> Bool {
        guard let viewLayer = view.layer else { return false }
        return layer.convert(layer.bounds, to: viewLayer).intersects(view.visibleRect)
    }
    #endif

    /// The pixels per point each layer is drawn at: the screen's for it, all of them reduced
    /// by the same fraction when together they would hold more than `maximumPixelCount`, none
    /// longer than `maximumLayerSidePixels` on a side and none below one pixel per point.
    /// Wanted scales that are not finite and positive leave a layer at one pixel per point.
    static func boundedScales(forLayerSizes sizes: [CGSize], wantedScales: [CGFloat]) -> [CGFloat] {
        let usableScales = wantedScales.map { scale in scale.isFinite && scale > 0 ? scale : 1 }
        let wantedPixelCount = zip(sizes, usableScales).reduce(0.0) { total, entry in total + entry.0.width * entry.0.height * entry.1 * entry.1 }
        let reduction = wantedPixelCount > CGFloat(maximumPixelCount) ? (CGFloat(maximumPixelCount) / wantedPixelCount).squareRoot() : 1
        return zip(sizes, usableScales).map { size, scale in
            let longestSide = max(size.width, size.height)
            let sideBound = longestSide > 0 ? maximumLayerSidePixels / longestSide : scale
            return max(1, min(scale * reduction, sideBound))
        }
    }

    private static let annotationSelector = NSSelectorFromString("annotation")

    /// The annotation a layer draws, which PDFKit's layer class answers by a selector of the same name.
    static func annotation(drawnBy layer: CALayer) -> PDFAnnotation? {
        guard layer.responds(to: annotationSelector) else { return nil }
        return layer.perform(annotationSelector)?.takeUnretainedValue() as? PDFAnnotation
    }

    #if canImport(UIKit)
    /// Whether the layer draws a picture placed on the page: a stamp, whose appearance is an image.
    static func showsAPicture(_ layer: CALayer) -> Bool {
        annotation(drawnBy: layer)?.type == PDFPicture.annotationTypeName
    }

    /// How many of the screen's pixels one point of the layer covers, through every transform
    /// above it: the zoom of PDFKit's scroll view and of the page's view, whatever space
    /// PDFKit lays its pages out in.
    private static func screenPixelsPerPoint(of layer: CALayer, in windowLayer: CALayer, screenScale: CGFloat) -> CGFloat {
        let bounds = layer.bounds
        guard bounds.width > 0, bounds.height > 0 else { return 1 }
        let shown = layer.convert(bounds, to: windowLayer)
        return (shown.width * shown.height / (bounds.width * bounds.height)).squareRoot() * screenScale
    }
    #endif

    /// Every annotation layer shown under the document's layer. The layers of Graphite's own views
    /// over a page (its Pencil canvas, with PencilKit's many tiles) are not looked into, nor
    /// an annotation layer's own sublayers.
    ///
    /// PDFKit hides the layer of an annotation that is not displayed, as Graphite's ink is while
    /// a page's canvas shows it, and keeps it: a page written as densely as a formula sheet has
    /// 6,000 of them. Drawing those again at the screen's resolution drew nothing anyone sees, on
    /// the main thread, from each stroke's appearance: about a second at each step of a zoom on
    /// such a notebook, and looking at them took 20 to 50 ms at every frame of a scroll.
    static func annotationLayers(under layer: CALayer, annotationLayerClass: AnyClass, includingEmptyStrokes: Bool = false) -> [CALayer] {
        var found: [CALayer] = []
        func look(under layer: CALayer) {
            for sublayer in layer.sublayers ?? [] where !sublayer.isHidden {
                if type(of: sublayer) == annotationLayerClass {
                    // A stroke whose page's ink layer draws it draws nothing in its own (`MacPDFPageInkLayers`).
                    if includingEmptyStrokes || annotation(drawnBy: sublayer)?.isDrawnByPageInkLayer != true { found.append(sublayer) }
                } else if !isGraphitesOwnOverlay(sublayer) {
                    look(under: sublayer)
                }
            }
        }
        look(under: layer)
        return found
    }

    /// The layers shown of the annotations `isWanted` takes, also of strokes that draw nothing in theirs.
    func layers(where isWanted: (PDFAnnotation) -> Bool) -> [CALayer] {
        guard let documentLayer = view?.documentView?.layer, let annotationLayerClass = Self.annotationLayerClass else { return [] }
        return Self.annotationLayers(under: documentLayer, annotationLayerClass: annotationLayerClass, includingEmptyStrokes: true)
            .filter { layer in Self.annotation(drawnBy: layer).map(isWanted) ?? false }
    }

    private static func isGraphitesOwnOverlay(_ layer: CALayer) -> Bool {
        #if canImport(UIKit)
        return layer.delegate is PDFPageOverlayView
        #else
        return false
        #endif
    }
}
