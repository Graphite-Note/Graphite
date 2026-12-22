/**
 * File: HapticMoment.swift
 * ------------------------
 * Layer: UI
 * Description: The few moments Graphite answers with a tap the finger feels: something committed,
 *              something snapping into place, a choice ticking past, a warning, something lining up
 *              with a guide, a stroke becoming a shape. SwiftUI views play them through
 *              `sensoryFeedback`, UIKit views through a player owned by the view, never faster than
 *              the system's own 25 a second. On an iPad the moments a Pencil makes are felt in the
 *              Apple Pencil Pro, which only a generator tied to a view and a point reaches.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 21/12/2026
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
    /// Something the Pencil or a finger moves lined up with a guide: a turn reaching a quarter,
    /// a card's edge meeting another's. Felt in the Apple Pencil Pro on an iPad, as a tick on a phone.
    case alignment
    /// A stroke became the shape it was meant to be.
    case shapeRecognized
    /// A scribble erased the strokes under it.
    case scribbleErased

    /// The SwiftUI feedback for the moment.
    var sensoryFeedback: SensoryFeedback {
        switch self {
        case .commit: .impact(weight: .light)
        case .snap: .impact(flexibility: .rigid, intensity: 0.7)
        case .selection: .selection
        case .warning: .warning
        case .alignment: .alignment
        case .shapeRecognized, .scribbleErased: .pathComplete
        }
    }

    /// What a UIKit view plays for the moment. An iPad has no Taptic Engine: the Pencil's moments
    /// go to the canvas feedback, which the Apple Pencil Pro plays; a phone keeps the tick it
    /// always had for a turn reaching a quarter.
    func feedbackKind(onPhone: Bool) -> HapticFeedbackKind {
        switch self {
        case .commit: .lightImpact
        case .snap: .rigidImpact
        case .selection: .selectionTick
        case .warning: .warning
        case .alignment: onPhone ? .selectionTick : .canvasAlignment
        case .shapeRecognized, .scribbleErased: .canvasPathCompleted
        }
    }
}

/// The feedback a UIKit generator plays: the phone's taps, and the canvas feedback of the
/// Apple Pencil Pro (`UICanvasFeedbackGenerator`).
enum HapticFeedbackKind: Equatable {
    case lightImpact, rigidImpact, selectionTick, warning, canvasAlignment, canvasPathCompleted
}

/// Tells when something being moved has just lined up, so the snap is felt once as it happens
/// and not again while it stays there; reaching another alignment is felt again.
struct AlignmentSnapFeel<Alignment: Equatable> {
    private var heldAlignment: Alignment?

    /// Starts at the alignment the moved thing already has, which is not felt.
    init(startingAt alignment: Alignment? = nil) {
        heldAlignment = alignment
    }

    /// The thing moved to an alignment, or to none. Returns whether it has just lined up.
    mutating func reach(_ alignment: Alignment?) -> Bool {
        defer { heldAlignment = alignment }
        guard let alignment else { return false }
        return alignment != heldAlignment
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

/// Plays `HapticMoment.commit` for what a person did through the workspace, where no view stays on screen to play it: a new
/// note opens over the list that asked for it, a bookmark is made from a menu.
@MainActor
final class CommitFeedback {
    /// Nil to play on the device; a test gives one that counts.
    private let output: (() -> Void)?

    init(output: (() -> Void)? = nil) { self.output = output }

    func play() {
        if let output { return output() }
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

#if canImport(UIKit)
/// Plays haptic moments for one UIKit view, from where the finger or the Pencil is, paced.
@MainActor
final class HapticPlayer {
    /// Receives what would be played, from which view and at which point, instead of the device.
    typealias Output = @MainActor (HapticFeedbackKind, UIView, CGPoint) -> Void

    private weak var view: UIView?
    private var pacing = HapticPacing()
    /// The time now, in seconds, from a clock that only moves forward.
    private let currentSeconds: () -> Double
    /// Nil to play on the device; a test gives one that records.
    private let output: Output?
    /// Kept between moments, so a snap prepared as a drag begins plays without the generator's start-up delay.
    private var canvasGenerator: UICanvasFeedbackGenerator?

    init(view: UIView, currentSeconds: @escaping () -> Double, output: Output? = nil) {
        self.view = view
        self.currentSeconds = currentSeconds
        self.output = output
    }

    /// Plays a moment at a point of the view, unless one played too recently.
    func play(_ moment: HapticMoment, at location: CGPoint) {
        guard let view, pacing.allowsHaptic(atSeconds: currentSeconds()) else { return }
        let kind = moment.feedbackKind(onPhone: view.traitCollection.userInterfaceIdiom == .phone)
        if let output {
            output(kind, view, location)
            return
        }
        switch kind {
        case .lightImpact: UIImpactFeedbackGenerator(style: .light, view: view).impactOccurred(at: location)
        case .rigidImpact: UIImpactFeedbackGenerator(style: .rigid, view: view).impactOccurred(intensity: 0.7, at: location)
        case .selectionTick: UISelectionFeedbackGenerator(view: view).selectionChanged(at: location)
        case .warning: UINotificationFeedbackGenerator(view: view).notificationOccurred(.warning, at: location)
        case .canvasAlignment: canvasFeedback(for: view).alignmentOccurred(at: location)
        case .canvasPathCompleted: canvasFeedback(for: view).pathCompleted(at: location)
        }
    }

    /// Readies the feedback of a moment about to happen, as a drag that can snap begins.
    func prepare(for moment: HapticMoment) {
        guard output == nil, let view else { return }
        switch moment.feedbackKind(onPhone: view.traitCollection.userInterfaceIdiom == .phone) {
        case .canvasAlignment, .canvasPathCompleted: canvasFeedback(for: view).prepare()
        case .lightImpact, .rigidImpact, .selectionTick, .warning: break
        }
    }

    private func canvasFeedback(for view: UIView) -> UICanvasFeedbackGenerator {
        if let canvasGenerator { return canvasGenerator }
        let generator = UICanvasFeedbackGenerator(view: view)
        canvasGenerator = generator
        return generator
    }
}
#endif
