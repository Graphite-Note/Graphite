/**
 * File: TouchUndoTaps.swift
 * -------------------------
 * Layer: UI
 * Description: Undo by touch on the iPad's PDFs, notebooks and drawings: a two-finger tap undoes and a three-finger tap
 *              redoes. What counts as such a tap (fingers, movement, time, the hand writing with the Pencil, a moving
 *              page), the wait that leaves iPadOS's own three-finger double tap to the system, and the setting that turns
 *              it off.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 15/12/2026
 */

import Foundation
import CoreGraphics

/// A step through a document's history asked for by touch.
enum TouchUndoCommand: Equatable {
    case undo, redo

    /// The words shown as the step is taken, with the step's name when the history has one ("Undo Drawing").
    func title(actionName: String) -> String {
        let verb = self == .undo ? "Undo" : "Redo"
        return actionName.isEmpty ? verb : "\(verb) \(actionName)"
    }

    /// The words shown when the history has no step to take.
    var nothingToDoTitle: String { self == .undo ? "Nothing to Undo" : "Nothing to Redo" }

    /// The symbol of the toolbar's own Undo and Redo buttons (`UndoRedoButtons`).
    var symbolName: String { self == .undo ? "arrow.uturn.backward" : "arrow.uturn.forward" }
}

/// What a set of fingers did between the first landing and the last lifting.
struct FingerTapObservation: Equatable {
    /// The most fingers on the screen at once.
    var peakFingerCount: Int
    /// How far the finger that moved most went from where it landed, in points.
    var largestFingerMovement: CGFloat
    /// How much the distance between the two fingers farthest apart changed, in points: a pinch.
    var spreadChange: CGFloat
    /// From the first finger landing to the last lifting, in seconds.
    var durationSeconds: TimeInterval
    /// Whether the fingers were taken for the hand writing with Apple Pencil at any moment they were checked
    /// (`TouchUndoTapRule.isWritingHand`).
    var wasWritingHand: Bool
    /// Whether the page was scrolling, gliding or zooming when the first finger landed: the
    /// fingers stopped it rather than tapped.
    var pageWasMoving: Bool
}

/// When fingers tapping a page undo or redo. A tap is short and still: a two-finger scroll or
/// a pinch that ends quickly moves its fingers, and the hand holding the Pencil is writing.
enum TouchUndoTapRule {
    /// How far a finger may drift and still tap, in points, as UIKit allows a tap.
    static let maximumFingerMovement: CGFloat = 10
    /// How much two fingers may move apart or together and still tap, in points; less than a
    /// finger's own drift, as a pinch that opens a little moves each finger only half as far.
    static let maximumSpreadChange: CGFloat = 6
    /// The longest a tap lasts, in seconds, from the first finger down to the last up.
    static let maximumDurationSeconds: TimeInterval = 0.3

    /// Whether fingers on a page are the hand writing with Apple Pencil, never a tap: the Pencil is on the screen, or,
    /// with palm rejection on, it hovers over the screen or has just left it, when palm rejection takes a hand on the
    /// page for one resting there to write (`PalmRejection.isHandResting`). A palm landing between two strokes tapped
    /// with two fingers and undid the writing (HUNT-422).
    static func isWritingHand(isPencilTouching: Bool, isPalmRejectionOn: Bool, isPencilActive: Bool) -> Bool {
        isPencilTouching || PalmRejection.isHandResting(isPalmRejectionOn: isPalmRejectionOn, isWriting: true, isPencilActive: isPencilActive)
    }

    /// The step a tap asks for, or none when the touches were not a tap.
    static func command(for observation: FingerTapObservation) -> TouchUndoCommand? {
        guard !observation.wasWritingHand, !observation.pageWasMoving,
              observation.largestFingerMovement <= maximumFingerMovement,
              observation.spreadChange <= maximumSpreadChange,
              observation.durationSeconds <= maximumDurationSeconds else { return nil }
        switch observation.peakFingerCount {
        case 2: return .undo
        case 3: return .redo
        default: return nil
        }
    }
}

/// Follows the fingers of one touch sequence, from the first landing to the last lifting, and
/// says what they did. Touches are told apart by an identity the caller gives them.
struct FingerTapTracker<TouchIdentity: Hashable> {
    private struct Finger {
        let start: CGPoint
        var location: CGPoint
    }

    private var fingers: [TouchIdentity: Finger] = [:]
    private var liftedFingers: [Finger] = []
    private var firstLandingSeconds: TimeInterval?
    private var lastLiftSeconds: TimeInterval?
    private var peakFingerCount = 0
    private var startSpread: CGFloat?
    private var largestSpreadChange: CGFloat = 0
    private var wasWritingHand = false
    private var pageWasMoving = false

    /// Fingers on the screen now.
    var fingerCountDown: Int { fingers.count }
    /// Whether every finger that landed has lifted.
    var hasEnded: Bool { firstLandingSeconds != nil && fingers.isEmpty }

    /// A finger landed at a point, in any fixed coordinate space, at a time in seconds.
    /// `isWritingHand` and `isPageMoving` are as they are at that moment.
    mutating func fingerDidLand(_ identity: TouchIdentity, at point: CGPoint, seconds: TimeInterval,
                                isWritingHand: Bool, isPageMoving: Bool) {
        if firstLandingSeconds == nil {
            firstLandingSeconds = seconds
            pageWasMoving = isPageMoving
        }
        wasWritingHand = wasWritingHand || isWritingHand
        fingers[identity] = Finger(start: point, location: point)
        peakFingerCount = max(peakFingerCount, fingers.count)
        // The spread is measured from when the most fingers are down.
        if fingers.count == peakFingerCount { startSpread = currentSpread() }
    }

    mutating func fingerDidMove(_ identity: TouchIdentity, to point: CGPoint) {
        guard fingers[identity] != nil else { return }
        fingers[identity]?.location = point
        if let startSpread, fingers.count == peakFingerCount, let spread = currentSpread() {
            largestSpreadChange = max(largestSpreadChange, abs(spread - startSpread))
        }
    }

    /// A finger lifted at a point and time; `isWritingHand` is as it is then.
    mutating func fingerDidLift(_ identity: TouchIdentity, at point: CGPoint, seconds: TimeInterval, isWritingHand: Bool) {
        fingerDidMove(identity, to: point)
        wasWritingHand = wasWritingHand || isWritingHand
        if let finger = fingers.removeValue(forKey: identity) { liftedFingers.append(finger) }
        lastLiftSeconds = seconds
    }

    /// Whether the touches so far can still end as a tap: three fingers at most, none gone too
    /// far, the fingers not pinching, not the writing hand and the page not moving. A recognizer
    /// gives up as soon as this is false rather than at the lift.
    var couldStillBeATap: Bool {
        guard peakFingerCount <= 3, !wasWritingHand, !pageWasMoving,
              largestSpreadChange <= TouchUndoTapRule.maximumSpreadChange else { return false }
        return (Array(fingers.values) + liftedFingers).allSatisfy { finger in
            Self.distance(from: finger.start, to: finger.location) <= TouchUndoTapRule.maximumFingerMovement
        }
    }

    /// What the fingers did, once the last has lifted; nil before.
    var observation: FingerTapObservation? {
        guard hasEnded, let firstLandingSeconds, let lastLiftSeconds else { return nil }
        let largestMovement = liftedFingers.map { finger in Self.distance(from: finger.start, to: finger.location) }.max() ?? 0
        return FingerTapObservation(peakFingerCount: peakFingerCount, largestFingerMovement: largestMovement,
                                    spreadChange: largestSpreadChange, durationSeconds: lastLiftSeconds - firstLandingSeconds,
                                    wasWritingHand: wasWritingHand, pageWasMoving: pageWasMoving)
    }

    /// The distance between the two fingers farthest apart, or nil with fewer than two down.
    private func currentSpread() -> CGFloat? {
        let points = fingers.values.map(\.location)
        guard points.count >= 2 else { return nil }
        var widest: CGFloat = 0
        for firstIndex in points.indices {
            for secondIndex in points.indices where secondIndex > firstIndex {
                widest = max(widest, Self.distance(from: points[firstIndex], to: points[secondIndex]))
            }
        }
        return widest
    }

    private static func distance(from start: CGPoint, to end: CGPoint) -> CGFloat {
        hypot(end.x - start.x, end.y - start.y)
    }
}

/// A three-finger tap redoes only once it is known not to be the first of iPadOS's own
/// three-finger double tap, which undoes: the redo waits as long as a double tap could take,
/// and fingers landing meanwhile take it back. The second tap of that double tap redoes nothing.
struct TouchUndoRedoHold {
    /// How long a redo waits for a second tap, in seconds: about the system's double-tap interval.
    static let waitSeconds: TimeInterval = 0.3

    /// When the tap whose redo waits ended.
    private(set) var heldSinceSeconds: TimeInterval?
    /// When a waiting redo was taken back by fingers landing: the tap they make is the double tap's second.
    private var interruptedAtSeconds: TimeInterval?

    /// Whether a redo is waiting.
    var isHolding: Bool { heldSinceSeconds != nil }

    /// A three-finger tap ended. Returns whether its redo is held; false for the second tap of a double tap.
    mutating func threeFingerTapDidEnd(atSeconds seconds: TimeInterval) -> Bool {
        if let interruptedAtSeconds, seconds - interruptedAtSeconds <= 2 * Self.waitSeconds {
            self.interruptedAtSeconds = nil
            return false
        }
        interruptedAtSeconds = nil
        heldSinceSeconds = seconds
        return true
    }

    /// Fingers landed: a redo still waiting is taken back.
    mutating func fingersDidLand(atSeconds seconds: TimeInterval) {
        guard let heldSinceSeconds else { return }
        self.heldSinceSeconds = nil
        if seconds - heldSinceSeconds <= Self.waitSeconds { interruptedAtSeconds = seconds }
    }

    /// The wait is over. Returns whether the held redo is to be done now.
    mutating func waitDidEnd(atSeconds seconds: TimeInterval) -> Bool {
        guard let heldSinceSeconds, seconds - heldSinceSeconds >= Self.waitSeconds - 0.001 else { return false }
        self.heldSinceSeconds = nil
        return true
    }
}

/// Settings › Drawings › "Tap with Two Fingers to Undo": on unless turned off, and only where
/// Apple Pencil writes, so the other hand undoes while the Pencil stays in the writing one.
/// The phone keeps shake to undo; the Mac has no touch screen.
enum TouchUndoPreference {
    static let key = "GraphiteTwoFingerTapUndo"

    /// Read as the fingers land, so a change applies to the next tap without opening the page again.
    static func isOn(in defaults: UserDefaults = .standard, device: SettingsDevice) -> Bool {
        device.writesWithApplePencil && (defaults.object(forKey: key) as? Bool ?? true)
    }
}
