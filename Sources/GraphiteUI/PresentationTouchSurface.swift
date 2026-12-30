/**
 * File: PresentationTouchSurface.swift
 * ------------------------------------
 * Layer: UI
 * Description: The touches on the device's presented slide: a finger's drags and taps move between slides, and
 *              Apple Pencil, touching or hovering, draws the laser or fading ink, which every screen shows. The
 *              controls drawn over the slide keep their touches.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore

/// The device's slide's touches, over the slide (decision 6, decision 9). UIKit's recognizers, not SwiftUI's
/// gestures, so a Pencil touch is told from a finger's and a swipe from a stroke.
struct PresentationTouchSurface: UIViewRepresentable {
    let presentation: NotePresentation
    /// Whether a finger draws too, as on PDF pages when Draw with Finger is on: then two fingers swipe.
    let drawsWithFinger: Bool
    let idleClock: any ApplicationClock
    /// The shape of the slide's canvas, which places the Pencil's marks on it.
    var canvasShape = SlideCanvasShape.widescreen
    /// Where SwiftUI controls are drawn over the slide, in the window's coordinates: touches there are theirs.
    var controlRegions: [CGRect] = []

    func makeUIView(context: Context) -> PresentationTouchSurfaceView {
        let surface = PresentationTouchSurfaceView(idleClock: idleClock)
        surface.attach(to: presentation, drawsWithFinger: drawsWithFinger)
        surface.canvasShape = canvasShape
        surface.controlRegions = controlRegions
        return surface
    }

    func updateUIView(_ surface: PresentationTouchSurfaceView, context: Context) {
        surface.attach(to: presentation, drawsWithFinger: drawsWithFinger)
        surface.canvasShape = canvasShape
        surface.controlRegions = controlRegions
    }

    static func dismantleUIView(_ surface: PresentationTouchSurfaceView, coordinator: ()) {
        surface.detach()
    }
}

/// The view behind `PresentationTouchSurface`: it reads its touches into moves of the presentation and marks of
/// the Pencil, and draws the marks in its own layer (`PresentationMarksView`).
@MainActor
final class PresentationTouchSurfaceView: UIView, UIGestureRecognizerDelegate {
    /// The presentation it moves and marks: its one link to its owner (FR-43).
    private weak var presentation: NotePresentation?
    private let marksView: PresentationMarksView
    /// The drag that carries the slide with it and turns it.
    private lazy var turnPan: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        recognizer.delegate = self
        return recognizer
    }()
    private lazy var tap: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        recognizer.delegate = self
        return recognizer
    }()
    private lazy var stroke: LaserTouchRecognizer = {
        let recognizer = LaserTouchRecognizer(target: self, action: #selector(handleStroke(_:)))
        recognizer.delegate = self
        return recognizer
    }()
    private lazy var hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
    /// Where controls are drawn over the slide, in the window's coordinates. A platform view is hit before the
    /// SwiftUI content drawn over it, so without this the slide took the taps meant for End and the Pencil menu.
    var controlRegions: [CGRect] = []
    /// The shape of the slide's canvas under the surface, which its marks are placed by.
    var canvasShape = SlideCanvasShape.widescreen {
        didSet { marksView.canvasShape = canvasShape }
    }

    init(idleClock: any ApplicationClock) {
        marksView = PresentationMarksView(idleClock: idleClock)
        super.init(frame: .zero)
        backgroundColor = .clear
        marksView.frame = bounds
        marksView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(marksView)
        for recognizer in [turnPan, tap, stroke, hover] as [UIGestureRecognizer] { addGestureRecognizer(recognizer) }
        // A short drag that springs back is not a tap too.
        tap.require(toFail: turnPan)
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityLabel = "Slide"
        accessibilityHint = "Swipe left or right to change slides."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("PresentationTouchSurfaceView is created in code.") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let windowPoint = convert(point, to: nil)
        guard !controlRegions.contains(where: { region in region.contains(windowPoint) }) else { return false }
        return super.point(inside: point, with: event)
    }

    func attach(to newPresentation: NotePresentation, drawsWithFinger: Bool) {
        if presentation !== newPresentation {
            presentation?.marks.unregister(marksView)
            presentation = newPresentation
            newPresentation.marks.register(marksView)
        }
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        let finger = NSNumber(value: UITouch.TouchType.direct.rawValue)
        stroke.allowedTouchTypes = drawsWithFinger ? [pencil, finger] : [pencil]
        turnPan.maximumNumberOfTouches = drawsWithFinger ? 2 : 1
        turnPan.minimumNumberOfTouches = drawsWithFinger ? 2 : 1
    }

    func detach() {
        presentation?.marks.unregister(marksView)
        presentation = nil
    }

    /// The layer the marks are drawn in, for tests.
    var marksLayer: PresentationMarksView { marksView }

    private var mapping: PresentationCanvasMapping { PresentationCanvasMapping(viewSize: bounds.size, canvasShape: canvasShape) }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let presentation, bounds.width > 0 else { return }
        let translation = recognizer.translation(in: self).x
        let velocity = recognizer.velocity(in: self).x
        let turning = PresentationTouches.move(forSwipeDistance: translation)
        let share = SlideDragMotion.followedShare(translation: translation, width: bounds.width, turnsSlide: presentation.turnsSlide(turning))
        switch recognizer.state {
        case .began, .changed:
            presentation.slideDrag.share = share
            if !GraphiteMotion.isReduced { marksView.transform = CGAffineTransform(translationX: share * bounds.width, y: 0) }
        case .ended:
            guard let move = SlideDragMotion.move(translation: translation, velocity: velocity, width: bounds.width) else {
                springBack(velocity: velocity)
                return
            }
            guard presentation.turnsSlide(move) else {
                presentation.move(move)
                springBack(velocity: velocity)
                return
            }
            // The next slide is `width` away on the other side of the finger.
            let destination = move == .next ? -bounds.width : bounds.width
            let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0),
                                                                  from: CGPoint(x: share * bounds.width, y: 0), to: CGPoint(x: destination, y: 0))
            // The marks go with the slide they were on, which clears them.
            marksView.transform = .identity
            withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity)) {
                presentation.move(move, releaseVelocity: relativeVelocity)
                presentation.slideDrag.share = 0
            }
        default:
            springBack(velocity: 0)
        }
    }

    /// Lets a slide that does not turn go back to its place, with the speed it was let go at.
    private func springBack(velocity: CGFloat) {
        guard let presentation else { return }
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0),
                                                              from: CGPoint(x: presentation.slideDrag.share * bounds.width, y: 0), to: .zero)
        let animation = GraphiteMotion.thrown(relativeVelocity: relativeVelocity)
        withAnimation(animation) { presentation.slideDrag.share = 0 }
        GraphiteMotion.animate(animation) { [marksView] in marksView.transform = .identity }
    }

    /// The drag begins only sideways.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === turnPan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = turnPan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        presentation?.move(PresentationTouches.move(forTapAtX: recognizer.location(in: self).x, width: bounds.width))
    }

    @objc private func handleStroke(_ recognizer: LaserTouchRecognizer) {
        guard let presentation else { return }
        let mapping = mapping
        let point = mapping.canvasPoint(fromViewPoint: recognizer.location(in: self))
        let width = recognizer.lineWidth / max(mapping.scale, 0.01)
        let slideWidth = canvasShape.canvasSize(in: bounds.size).width
        switch recognizer.state {
        case .began: presentation.draw(.begin(point: point, width: width), slideWidth: slideWidth)
        case .changed: presentation.draw(.extend(point: point, width: width), slideWidth: slideWidth)
        default: presentation.draw(.end, slideWidth: slideWidth)
        }
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        // Only Apple Pencil hovers over the slide; a pointer's hover is not pointing.
        guard let presentation, stroke.state == .possible || stroke.state == .failed else { return }
        switch recognizer.state {
        case .began, .changed:
            let point = recognizer.zOffset > 0 ? mapping.canvasPoint(fromViewPoint: recognizer.location(in: self)) : nil
            presentation.marks.draw(.dot(point: point, isHovering: true))
        default:
            presentation.marks.draw(.dot(point: nil, isHovering: false))
        }
    }

    /// A finger's tap moves slides even while fingers draw.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === tap || otherGestureRecognizer === tap
    }

    /// A hand resting on the screen while the Pencil writes neither draws nor moves slides.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !CanvasToolTouches.isHandResting(touch)
    }
}
#endif
