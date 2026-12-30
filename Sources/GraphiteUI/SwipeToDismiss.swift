/**
 * File: SwipeToDismiss.swift
 * --------------------------
 * Layer: UI
 * Description: A banner or a bar that came from an edge can be pushed back over it: it follows the finger, gives a
 *              little the other way, and leaves at the finger's speed, as a notification does. The Mac keeps the buttons.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// The arithmetic of a swipe toward the edge something came from. Distances and speeds are positive toward that edge.
enum SwipeDismissal {
    /// How far it gives when pulled away from its edge, at most.
    static let givingPoints: Double = 24
    /// Below this the finger has hardly moved, whatever its speed.
    static let minimumTranslation: Double = 8

    /// One to one toward the edge, a rubber band away from it.
    static func followedDistance(translation: Double) -> Double {
        translation >= 0 ? translation : GestureMotion.rubberBand(overshoot: translation, ceiling: givingPoints)
    }

    /// Whether it leaves: from where the finger would have taken it, at least half of its height.
    static func dismisses(translation: Double, velocity: Double, heightPoints: Double) -> Bool {
        guard translation >= minimumTranslation else { return false }
        return translation + GestureMotion.projectedDistance(velocity: velocity) >= max(heightPoints / 2, 24)
    }
}

extension View {
    /// Lets a finger push this back over `edge`. `contentIdentity` says what is shown, so what comes next starts in
    /// its place.
    @ViewBuilder func swipeToDismiss(toward edge: VerticalEdge, contentIdentity: some Equatable,
                                     isSwiping: Binding<Bool> = .constant(false),
                                     dismiss: @escaping () -> Void) -> some View {
        #if os(macOS)
        self
        #else
        modifier(SwipeToDismiss(edge: edge, contentIdentity: contentIdentity, isSwiping: isSwiping, dismiss: dismiss))
        #endif
    }
}

#if !os(macOS)
private struct SwipeToDismiss<Identity: Equatable>: ViewModifier {
    let edge: VerticalEdge
    let contentIdentity: Identity
    /// True while a finger swipes and for the turn in which it lets go, so a button under it does not act.
    let isSwiping: Binding<Bool>
    let dismiss: () -> Void
    /// Set by a swipe that threw it out, so the gesture's end does not bring it back.
    @State private var isLeaving = false
    @State private var offsetPoints: CGFloat = 0
    @State private var heightPoints: CGFloat = 0
    @GestureState private var isFingerSwiping = false

    /// Down the screen is toward the bottom edge.
    private var sign: CGFloat { edge == .bottom ? 1 : -1 }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in heightPoints = height }
            .offset(y: offsetPoints)
            // In the screen's space: what is dragged moves with the finger.
            .simultaneousGesture(DragGesture(minimumDistance: SwipeDismissal.minimumTranslation, coordinateSpace: .global)
                .updating($isFingerSwiping) { _, isFingerSwiping, _ in isFingerSwiping = true }
                .onChanged { value in
                    isSwiping.wrappedValue = true
                    isLeaving = false
                    offsetPoints = sign * SwipeDismissal.followedDistance(translation: sign * value.translation.height)
                }
                .onEnded { value in finish(translation: sign * value.translation.height, velocity: sign * value.velocity.height) })
            // The system took the touch away, so no end comes.
            .onChange(of: isFingerSwiping) {
                guard !isFingerSwiping else { return }
                Task {
                    isSwiping.wrappedValue = false
                    if offsetPoints != 0, !isLeaving { withAnimation(GraphiteMotion.animation(for: .control)) { offsetPoints = 0 } }
                }
            }
            .onChange(of: contentIdentity) {
                offsetPoints = 0
                isLeaving = false
            }
    }

    private func finish(translation: CGFloat, velocity: CGFloat) {
        let leaves = SwipeDismissal.dismisses(translation: translation, velocity: velocity, heightPoints: heightPoints)
        isLeaving = leaves
        // Far enough past the edge, with the room around it, that nothing stays in view.
        let end = leaves ? sign * (heightPoints * 2 + 40) : 0
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: 0, dy: sign * velocity),
                                                              from: CGPoint(x: 0, y: offsetPoints), to: CGPoint(x: 0, y: end))
        withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity), completionCriteria: .logicallyComplete) {
            offsetPoints = end
        } completion: {
            if leaves { dismiss() }
        }
    }
}
#endif
