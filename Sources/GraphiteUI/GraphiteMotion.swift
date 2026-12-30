/**
 * File: GraphiteMotion.swift
 * --------------------------
 * Layer: UI
 * Description: Graphite's motion: three named springs used by every animation, a spring that
 *              starts with a gesture's speed, and the fade that replaces a slide under Reduce Motion.
 *              On the Mac they are shorter and never bounce, and commands don't animate.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import SwiftUI

/// What is moving, which decides how it moves. Every animation is a spring, so a motion that
/// is interrupted continues from where it is, with the speed it had, instead of restarting
/// on a fixed path as a timed curve does.
enum MotionRole {
    /// A control answering a tap: a fold, a toggle, a row appearing, a menu or a notice.
    case control
    /// A surface coming or going: an overlay, the tab overview, a picture opening, a page.
    case surface
    /// Something the finger let go of: a panel dropped in a corner, a sheet flicked away.
    /// It keeps the finger's speed and settles with a little bounce.
    case thrown
}

/// Graphite's motion: slides, folds and animated scrolling, which Apple asks apps to drop
/// when Reduce Motion is on, or to replace with a fade.
@MainActor
enum GraphiteMotion {
    /// How long each role takes to settle, in seconds, and how much it bounces (0 none, 1 most).
    /// A pointer is quicker than a finger and sits farther from what moves: on the Mac motion is short and doesn't bounce.
    #if os(macOS)
    private static let controlSettleSeconds = 0.15
    private static let surfaceSettleSeconds = 0.2
    private static let thrownSettleSeconds = 0.25
    private static let thrownBounce = 0.0
    #else
    private static let controlSettleSeconds = 0.25
    private static let surfaceSettleSeconds = 0.35
    private static let thrownSettleSeconds = 0.45
    private static let thrownBounce = 0.2
    #endif
    private static let thrownAwaySettleSeconds = 0.25

    static var isReduced: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    /// How long a role's spring takes to settle, for what steps a spring of its own frame by frame (`CameraSpring`).
    static func settleSeconds(for role: MotionRole) -> Double {
        switch role {
        case .control: controlSettleSeconds
        case .surface: surfaceSettleSeconds
        case .thrown: thrownSettleSeconds
        }
    }

    /// The spring for a role, or none when Reduce Motion is on.
    static func animation(for role: MotionRole) -> Animation? {
        isReduced ? nil : spring(for: role)
    }

    /// The motion of what a key, a menu item or a toolbar button changes: none on the Mac, where such a change is there at
    /// once as in Apple's Mac apps; elsewhere the role's spring.
    static func commandAnimation(for role: MotionRole) -> Animation? {
        #if os(macOS)
        nil
        #else
        animation(for: role)
        #endif
    }

    /// A thrown spring that starts at the gesture's speed: `relativeVelocity` is the speed at
    /// release divided by the distance left to travel (`GestureMotion.relativeVelocity`), so
    /// the motion continues the finger's instead of starting from rest. None under Reduce Motion.
    static func thrown(relativeVelocity: Double) -> Animation? {
        isReduced ? nil : .interpolatingSpring(Spring(duration: thrownSettleSeconds, bounce: thrownBounce),
                                               initialVelocity: relativeVelocity)
    }

    /// A thrown spring for what leaves the screen: shorter and with no bounce, as nothing is there to be seen settling and
    /// what comes after waits for its end. None under Reduce Motion.
    static func thrownAway(relativeVelocity: Double) -> Animation? {
        isReduced ? nil : .interpolatingSpring(Spring(duration: thrownAwaySettleSeconds, bounce: 0), initialVelocity: relativeVelocity)
    }

    /// A slide in from an edge, or a fade when Reduce Motion is on.
    static func slide(from edge: Edge) -> AnyTransition {
        isReduced ? .opacity : .move(edge: edge)
    }

    /// The spring itself, without the Reduce Motion check, for UIKit animations and tests.
    static func spring(for role: MotionRole) -> Animation {
        switch role {
        #if os(macOS)
        case .control: .smooth(duration: controlSettleSeconds)
        #else
        case .control: .snappy(duration: controlSettleSeconds)
        #endif
        case .surface: .smooth(duration: surfaceSettleSeconds)
        case .thrown: .spring(duration: thrownSettleSeconds, bounce: thrownBounce)
        }
    }

    #if canImport(UIKit)
    /// Changes UIKit views as `animation`, or at once when it is nil, as `animation(for:)` and `thrown` are under Reduce Motion.
    @MainActor static func animate(_ animation: Animation?, changes: @escaping () -> Void, completion: (() -> Void)? = nil) {
        guard let animation else {
            changes()
            completion?()
            return
        }
        UIView.animate(animation, changes: changes, completion: completion)
    }
    #endif
}
