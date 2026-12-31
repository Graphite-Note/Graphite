/**
 * File: SlidingPeriods.swift
 * --------------------------
 * Layer: UI
 * Description: A calendar's month or week that follows a finger to the one beside it and slides there for an arrow or
 *              Today, as Apple's Calendar pages. The Mac and Reduce Motion fade instead.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The arithmetic of swiping from one period to another.
enum PeriodSwipe {
    /// How much of the width the swipe has to reach, projected.
    static let turningShare: Double = 0.5
    static let minimumTranslation: Double = 20

    /// The period drawn at rest once a slide to `incomingPosition`, if one runs, has been ended.
    static func shownPosition(_ shownPosition: Int, finishingSlideTo incomingPosition: Int?) -> Int {
        incomingPosition ?? shownPosition
    }

    /// 1 to the later period (a swipe to the left), -1 to the earlier one, 0 to stay: decided from where the finger was
    /// going, so a flick turns as surely as a long drag.
    static func step(translation: Double, velocity: Double, width: Double) -> Int {
        guard width > 0, abs(translation) >= minimumTranslation else { return 0 }
        let projectedEnd = translation + GestureMotion.projectedDistance(velocity: velocity)
        guard (projectedEnd < 0) == (translation < 0), abs(projectedEnd) >= width * turningShare else { return 0 }
        return translation < 0 ? 1 : -1
    }
}

/// How far the finger or the slide has taken the pages.
@MainActor @Observable
private final class PeriodOffset {
    var points: CGFloat = 0
}

private struct PeriodShift: ViewModifier {
    let offset: PeriodOffset
    /// Where the page stands while nothing moves it.
    let rest: CGFloat

    func body(content: Content) -> some View {
        content.offset(x: offset.points + rest)
    }
}

/// Draws the period at `position`, a count that goes up by one with each later month or week.
struct SlidingPeriods<Page: View>: View {
    let position: Int
    /// Moves one period on (1) or back (-1), as a swipe asks.
    let step: (Int) -> Void
    @ViewBuilder let page: (Int) -> Page

    /// The period drawn at rest, which is behind `position` while the pages slide.
    @State private var shownPosition: Int
    @State private var incomingPosition: Int?
    /// Read only where the pages are moved, so that a finger's swipe does not build them again each frame.
    @State private var offset = PeriodOffset()
    @State private var widthPoints: CGFloat = 0
    @State private var isSwiping = false
    @State private var releaseVelocity: CGFloat = 0
    @State private var slideCount = 0

    init(position: Int, step: @escaping (Int) -> Void, @ViewBuilder page: @escaping (Int) -> Page) {
        self.position = position
        self.step = step
        self.page = page
        _shownPosition = State(initialValue: position)
    }

    var body: some View {
        #if os(macOS)
        page(position).fadesIn(onChangeOf: position)
        #else
        if GraphiteMotion.isReduced {
            page(position).fadesIn(onChangeOf: position)
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in widthPoints = width }
                .gesture(swipe)
        } else {
            slidingPages
        }
        #endif
    }

    #if !os(macOS)
    private var slidingPages: some View {
        // A stack, not an overlay: a month with a week more than the one on screen gets its room.
        ZStack(alignment: .top) {
            page(shownPosition)
                .modifier(PeriodShift(offset: offset, rest: 0))
            // The neighbours are made only while they can be seen.
            if let incomingPosition {
                neighbour(incomingPosition, side: incomingPosition > shownPosition ? 1 : -1)
            } else if isSwiping {
                neighbour(shownPosition - 1, side: -1)
                neighbour(shownPosition + 1, side: 1)
            }
        }
            .clipped()
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in widthPoints = width }
            .gesture(swipe)
            .onChange(of: position) { _, newPosition in slide(to: newPosition) }
            // Left and come back to, or changed while no slide ran.
            .onAppear { if incomingPosition == nil { shownPosition = position } }
    }

    private func neighbour(_ position: Int, side: CGFloat) -> some View {
        page(position)
            .frame(width: widthPoints)
            .modifier(PeriodShift(offset: offset, rest: side * widthPoints))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func slide(to newPosition: Int) {
        // A slide under way ends where it was going, and the next starts from there.
        finishSlideUnderWay()
        guard newPosition != shownPosition, widthPoints > 0 else {
            shownPosition = newPosition
            incomingPosition = nil
            offset.points = 0
            return
        }
        slideCount += 1
        let thisSlide = slideCount
        incomingPosition = newPosition
        let end = newPosition > shownPosition ? -widthPoints : widthPoints
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: releaseVelocity, dy: 0),
                                                              from: CGPoint(x: offset.points, y: 0), to: CGPoint(x: end, y: 0))
        let animation = releaseVelocity == 0 ? GraphiteMotion.animation(for: .surface) : GraphiteMotion.thrown(relativeVelocity: relativeVelocity)
        releaseVelocity = 0
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            offset.points = end
        } completion: {
            guard thisSlide == slideCount else { return }
            shownPosition = newPosition
            incomingPosition = nil
            offset.points = 0
        }
    }

    private func finishSlideUnderWay() {
        guard let incomingPosition else { return }
        shownPosition = PeriodSwipe.shownPosition(shownPosition, finishingSlideTo: incomingPosition)
        self.incomingPosition = nil
        offset.points = 0
        // Its completion comes late, and must not undo what follows.
        slideCount += 1
    }

    private var swipe: some UIGestureRecognizerRepresentable {
        HorizontalSwipeGesture(changed: { translation in
            // Else the old period would be drawn again under the finger of a second quick swipe.
            finishSlideUnderWay()
            isSwiping = true
            offset.points = min(max(translation, -widthPoints), widthPoints)
        }, ended: finishSwipe)
    }

    private func finishSwipe(translation: CGFloat, velocity: CGFloat) {
        let turn = PeriodSwipe.step(translation: translation, velocity: velocity, width: widthPoints)
        if turn != 0 {
            releaseVelocity = velocity
            isSwiping = false
            step(turn)
            return
        }
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0),
                                                              from: CGPoint(x: offset.points, y: 0), to: .zero)
        withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity), completionCriteria: .logicallyComplete) {
            offset.points = 0
        } completion: {
            if offset.points == 0 { isSwiping = false }
        }
    }
    #endif
}

#if canImport(UIKit)
/// A sideways pan, which leaves scrolling up and down, a long press that lifts an entry and the edges of the screen to
/// their own gestures.
private struct HorizontalSwipeGesture: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    /// Where a swipe from the screen's edge starts, which goes back or shows a panel.
    private static let screenEdgeWidth: CGFloat = 24

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view?.window).x
        switch recognizer.state {
        case .began, .changed: changed(translation)
        case .ended: ended(translation, recognizer.velocity(in: recognizer.view?.window).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let location = pan.location(in: window).x
            let edgeWidth = HorizontalSwipeGesture.screenEdgeWidth
            guard location > edgeWidth, location < window.bounds.width - edgeWidth else { return false }
            let velocity = pan.velocity(in: window)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }

        /// The panel or page around the calendar waits: a swipe on the grid turns it.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer is UIPanGestureRecognizer && !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer)
        }
    }
}
#endif
