/**
 * File: CanvasRenderCover.swift
 * -----------------------------
 * Layer: UI
 * Description: A picture of a Pencil canvas as it was, shown in its place while PencilKit draws the canvas again, and a
 *              picture of its opaque ink under the first stroke after a new layout, so the ink never disappears or fades
 *              for the frames PencilKit has not drawn it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit

/// The canvas as it was, shown in its place while PencilKit draws it again.
///
/// PencilKit draws a drawing it is given anew, and a canvas whose size or zoom changes again
/// at its new size: for 30 to 55 milliseconds, two to four frames and longer on a page of
/// many strokes, it shows none of its ink, then fades the tiles it drew in over about 100
/// milliseconds (simulator recordings, ink counted frame by frame). A picture of the canvas as
/// it was is laid over it, beside it in its superview, and the canvas's own content is hidden
/// under an empty mask: laid over the canvas still showing, the picture would darken every
/// translucent stroke. It goes `settleSeconds` after PencilKit last reports the canvas drawn
/// (`PKCanvasViewDelegate.canvasViewDidFinishRendering`), once its tiles have faded in, and at
/// the latest after `longestSeconds`. A stroke begun meanwhile shows at once: the mask goes and
/// the picture stays over the ink until the canvas is drawn.
///
/// The first stroke after the canvas was laid out again at a new size, zoom or part of the
/// page is the other moment PencilKit shows less than the ink: as the stroke begins it hands
/// the ink from its drawn tiles to the view that draws strokes live, which has not drawn the
/// drawing since, and for two to four frames a tile-shaped part of the ink was gone (3 of 10
/// zooms followed by a stroke in a simulator). PencilKit reports nothing drawn during a stroke,
/// so a picture of the canvas's opaque ink on screen, drawn away from the main thread once the
/// layout has settled (`makeOpaqueInkPicture`), lies under the canvas for `underlaySeconds`
/// from that stroke's beginning. Translucent ink, the highlighter's above all, is left out of
/// it: shown twice, a highlight went darker for as long as the picture stayed.
@MainActor
final class CanvasRenderCover {
    private weak var canvas: UIView?
    private var picture: UIView?
    private var expiry: DispatchWorkItem?
    private var pendingRemoval: DispatchWorkItem?
    /// What waits for the canvas to be drawn, such as the page's annotations to hide under it.
    private var actionsWhenUncovered: [@MainActor () -> Void] = []

    /// The picture under the canvas for the first stroke after it was laid out again.
    private var underlay: UIView?
    private var underlayExpiry: DispatchWorkItem?
    private var underlayPreparation: DispatchWorkItem?
    private var preparedUnderlay: (picture: UIImage, frame: CGRect)?
    private var layoutCount = 0
    private var isLaidOutSinceLastStroke = false
    /// Draws the canvas's opaque ink on screen away from the main thread and hands back the picture with its frame in the
    /// canvas's superview; nil when there is none to draw.
    var makeOpaqueInkPicture: ((@escaping @MainActor (UIImage, CGRect) -> Void) -> Void)?

    /// How long the picture stays after PencilKit reports the canvas drawn: the tiles it drew fade in over about 100 ms,
    /// and a report can be the drawing before's.
    static let settleSeconds: TimeInterval = 0.15
    /// The longest the canvas stays covered, should PencilKit not report the canvas drawn.
    static let longestSeconds: TimeInterval = 0.5
    /// How long the picture of the opaque ink lies under the first stroke after a layout: the two to four frames
    /// PencilKit's live view takes to draw the ink, and a few more.
    static let underlaySeconds: TimeInterval = 0.12
    /// How long after a layout the picture of the opaque ink is drawn: once a zoom or a scroll has settled.
    static let underlayPreparationSeconds: TimeInterval = 0.3

    init(canvas: UIView) {
        self.canvas = canvas
    }

    var isCovering: Bool { picture != nil }
    var isUnderlaying: Bool { underlay != nil }
    var hasPreparedUnderlay: Bool { preparedUnderlay != nil }

    /// Lays the picture of the canvas as it is over it. A cover already laid stays, with its picture
    /// and a later expiry: the canvas under it is hidden, so a picture taken now would be empty.
    /// `whenUncovered` runs once the cover goes, or on the next turn when there is none to lay.
    ///
    /// `shownArea`, in the canvas's superview, is what of the canvas's page is on screen. A picture shows only the
    /// part of the page the canvas covered when it was taken: when that part does not hold what is on screen, as after a
    /// fast scroll moved a PDF page's canvas to another part of its page (`PDFCanvasShownRegion`), no cover is laid and
    /// one already laid goes, so the ink PencilKit draws there is not hidden under the empty mask (HUNT-433).
    func cover(showing shownArea: CGRect? = nil, whenUncovered: (@MainActor () -> Void)? = nil) {
        if let whenUncovered { actionsWhenUncovered.append(whenUncovered) }
        guard let canvas else { return }
        if let shownArea, !shownArea.isNull, !shownArea.isEmpty,
           !(picture?.frame ?? canvas.frame).insetBy(dx: -0.5, dy: -0.5).contains(shownArea) {
            remove()
            return
        }
        if picture != nil {
            scheduleExpiry()
            return
        }
        guard canvas.window != nil, let superview = canvas.superview, let canvasAsItWas = canvas.snapshotView(afterScreenUpdates: false) else {
            if whenUncovered != nil { DispatchQueue.main.async { [weak self] in self?.runActionsIfUncovered() } }
            return
        }
        canvasAsItWas.isUserInteractionEnabled = false
        canvasAsItWas.bounds = CGRect(origin: .zero, size: canvas.bounds.size)
        canvasAsItWas.center = canvas.center
        canvasAsItWas.transform = canvas.transform
        superview.insertSubview(canvasAsItWas, aboveSubview: canvas)
        picture = canvasAsItWas
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.layer.mask = CALayer()
        CATransaction.commit()
        scheduleExpiry()
    }

    /// PencilKit has drawn the canvas: the picture goes once the tiles have faded in. A later report, of more drawn,
    /// moves that on.
    func canvasDidFinishRendering() {
        guard picture != nil else { return }
        pendingRemoval?.cancel()
        let removal = DispatchWorkItem { [weak self] in self?.remove() }
        pendingRemoval = removal
        Self.run(removal, after: Self.settleSeconds)
    }

    /// The canvas was laid out at a new size, zoom or part of its page: once the layout has settled, a picture of its
    /// opaque ink on screen is drawn for its next stroke.
    func canvasWasLaidOutAgain() {
        isLaidOutSinceLastStroke = true
        layoutCount += 1
        preparedUnderlay = nil
        underlayPreparation?.cancel()
        let preparation = DispatchWorkItem { [weak self] in self?.prepareUnderlay() }
        underlayPreparation = preparation
        Self.run(preparation, after: Self.underlayPreparationSeconds)
    }

    private func prepareUnderlay() {
        underlayPreparation = nil
        guard isLaidOutSinceLastStroke, let makeOpaqueInkPicture else { return }
        let layoutWhenAsked = layoutCount
        makeOpaqueInkPicture { [weak self] picture, frame in
            guard let self, self.layoutCount == layoutWhenAsked, self.isLaidOutSinceLastStroke else { return }
            self.preparedUnderlay = (picture, frame)
        }
    }

    /// A stroke begins: it shows at once, never under the empty mask, and the picture stays over the ink PencilKit may
    /// not have drawn again yet. The first stroke after a layout has the picture of the opaque ink under it.
    func strokeDidBegin() {
        let isFirstAfterLayout = isLaidOutSinceLastStroke
        isLaidOutSinceLastStroke = false
        underlayPreparation?.cancel()
        underlayPreparation = nil
        let prepared = preparedUnderlay
        preparedUnderlay = nil
        guard let canvas else { return }
        if picture != nil {
            guard canvas.layer.mask != nil else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            canvas.layer.mask = nil
            CATransaction.commit()
            return
        }
        guard isFirstAfterLayout, underlay == nil, let prepared, let superview = canvas.superview else { return }
        let opaqueInk = UIImageView(image: prepared.picture)
        opaqueInk.isUserInteractionEnabled = false
        opaqueInk.frame = prepared.frame
        superview.insertSubview(opaqueInk, belowSubview: canvas)
        underlay = opaqueInk
        let expiry = DispatchWorkItem { [weak self] in self?.removeUnderlay() }
        underlayExpiry = expiry
        Self.run(expiry, after: Self.underlaySeconds)
    }

    private func removeUnderlay() {
        underlayExpiry?.cancel()
        underlayExpiry = nil
        underlay?.removeFromSuperview()
        underlay = nil
    }

    /// Takes the picture away and shows the canvas's own content.
    func remove() {
        expiry?.cancel()
        expiry = nil
        pendingRemoval?.cancel()
        pendingRemoval = nil
        if let picture {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            canvas?.layer.mask = nil
            picture.removeFromSuperview()
            runActionsIfUncovered(holdingPicture: true)
            CATransaction.commit()
            self.picture = nil
        }
        runActionsIfUncovered()
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in self?.remove() }
        self.expiry = expiry
        Self.run(expiry, after: Self.longestSeconds)
    }

    /// The one timer of what stands in for the page until it is drawn, the cover's pictures and a kept shape's preview:
    /// what PencilKit reports, or does not, decides when the picture goes, and no clock a test could advance does; the
    /// wait is a handful of frames.
    static func run(_ workItem: DispatchWorkItem, after seconds: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: workItem)
    }

    /// Runs what waited for the canvas, in the transaction that shows it when there is one.
    private func runActionsIfUncovered(holdingPicture: Bool = false) {
        guard holdingPicture || picture == nil, !actionsWhenUncovered.isEmpty else { return }
        let actions = actionsWhenUncovered
        actionsWhenUncovered.removeAll()
        for action in actions { action() }
    }
}

extension HistoryCanvasView {
    /// Ink whose stroke drawn twice looks as drawn once: opaque, and of an ink with no grain or wash.
    static func isOpaque(_ ink: PKInk) -> Bool {
        var alpha: CGFloat = 0
        ink.color.getWhite(nil, alpha: &alpha)
        return alpha >= 0.999 && [PKInk.InkType.pen, .monoline, .fountainPen].contains(ink.inkType)
    }

    /// Draws the strokes of opaque ink the canvas shows on screen, at a pixel a screen point, away from the main thread,
    /// and hands back the picture with its frame in the canvas's superview (`CanvasRenderCover`). Nothing when no such
    /// stroke is on screen.
    func drawOpaqueInkOnScreen(then deliver: @escaping @MainActor (UIImage, CGRect) -> Void) {
        guard let window, let superview, zoomScale > 0 else { return }
        let shown = bounds.intersection(convert(window.bounds, from: window))
        guard !shown.isNull, !shown.isEmpty else { return }
        // The canvas's points are the drawing's times its zoom.
        let drawingRegion = CGRect(x: shown.minX / zoomScale, y: shown.minY / zoomScale, width: shown.width / zoomScale, height: shown.height / zoomScale)
        let opaqueStrokes = drawing.strokes.filter { stroke in Self.isOpaque(stroke.ink) && stroke.renderBounds.intersects(drawingRegion) }
        guard !opaqueStrokes.isEmpty else { return }
        let frame = convert(shown, to: superview)
        let request = OpaqueInkPictureRequest(drawing: PKDrawing(strokes: opaqueStrokes), region: drawingRegion, scale: zoomScale,
                                              traits: traitCollection)
        Task { @MainActor in
            guard let picture = await request.picture() else { return }
            deliver(picture, frame)
        }
    }
}

/// A picture of strokes in a region of a drawing, drawn away from the main thread in the canvas's appearance.
private struct OpaqueInkPictureRequest: Sendable {
    let drawing: PKDrawing
    let region: CGRect
    let scale: CGFloat
    let traits: UITraitCollection

    nonisolated func picture() async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var picture: UIImage?
                traits.performAsCurrent { picture = drawing.image(from: region, scale: scale) }
                continuation.resume(returning: picture)
            }
        }
    }
}
#endif
