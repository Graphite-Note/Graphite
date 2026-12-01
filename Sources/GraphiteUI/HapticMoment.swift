/**
 * File: HapticMoment.swift
 * ------------------------
 * Layer: UI
 * Description: The few moments Graphite answers with a tap the finger feels: something committed,
 *              something snapping into place, a choice ticking past, a warning. SwiftUI views play
 *              them through `sensoryFeedback`, UIKit views through a player owned by the view, never
 *              faster than the system's own 25 a second.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// A moment that gets a haptic. A haptic marks something that happened, never plain
/// navigation: a tap on a list row or a button the eye already sees respond gets none.
/// The system's own setting (Settings › Sounds & Haptics › System Haptics) turns all of
/// them off; Graphite has no setting of its own.
enum HapticMoment {
    /// Something changed in the note or the vault: a task ticked, an item removed or moved.
    case commit
    /// Something the finger moved settled into a place: a panel in a corner, a full swipe
    /// crossing its threshold, a picture's turn snapping to a quarter.
    case snap
    /// A choice moving past while the finger slides through a list of them.
    case selection
    /// Something did not happen as asked.
    case warning

    /// The SwiftUI feedback for the moment.
    var sensoryFeedback: SensoryFeedback {
        switch self {
        case .commit: .impact(weight: .light)
        case .snap: .impact(flexibility: .rigid, intensity: 0.7)
        case .selection: .selection
        case .warning: .warning
        }
    }
}

/// Keeps haptics at or below the rate the system plays them at, so a fast run of ticks
/// is felt as distinct taps rather than a buzz.
struct HapticPacing {
    /// The shortest time between two haptics, in seconds: 25 a second, as iOS limits its own.
    static let minimumIntervalSeconds: Double = 1.0 / 25
    private var lastPlayedSeconds: Double?

    /// Whether a haptic may play at a time, in seconds; records it when it may.
    mutating func allowsHaptic(atSeconds now: Double) -> Bool {
        if let lastPlayedSeconds, now - lastPlayedSeconds < Self.minimumIntervalSeconds { return false }
        lastPlayedSeconds = now
        return true
    }
}

#if canImport(UIKit)
/// Plays haptic moments for one UIKit view, from where the finger is, paced.
@MainActor
final class HapticPlayer {
    private weak var view: UIView?
    private var pacing = HapticPacing()
    /// The time now, in seconds, from a clock that only moves forward.
    private let currentSeconds: () -> Double

    init(view: UIView, currentSeconds: @escaping () -> Double) {
        self.view = view
        self.currentSeconds = currentSeconds
    }

    /// Plays a moment at a point of the view, unless one played too recently.
    func play(_ moment: HapticMoment, at location: CGPoint) {
        guard let view, pacing.allowsHaptic(atSeconds: currentSeconds()) else { return }
        switch moment {
        case .commit: UIImpactFeedbackGenerator(style: .light, view: view).impactOccurred(at: location)
        case .snap: UIImpactFeedbackGenerator(style: .rigid, view: view).impactOccurred(intensity: 0.7, at: location)
        case .selection: UISelectionFeedbackGenerator(view: view).selectionChanged(at: location)
        case .warning: UINotificationFeedbackGenerator(view: view).notificationOccurred(.warning, at: location)
        }
    }
}
#endif
