/**
 * File: InteractionHintCoordinator.swift
 * --------------------------------------
 * Layer: UI
 * Description: The rules of the iPad's hints: each shows once ever (kept in the app's preferences, not the vault),
 *              at most one in a session, only on an iPad, never while Apple Pencil is on the screen or has just
 *              left it, or while a keyboard is typed into.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation
import GraphiteCore

/// What the person's hands are doing, which keeps a hint off the screen: a Pencil stroke or a
/// touch is down or just lifted, or the keyboard typed a moment ago. Times are on one clock
/// (seconds), read by the caller.
struct InteractionHintActivity: Equatable {
    /// How long after a stroke lifts the person is still taken to be writing.
    static let pencilLingeringSeconds: TimeInterval = 1.5
    /// How long after a key the person is still taken to be typing.
    static let typingLingeringSeconds: TimeInterval = 2

    private(set) var isPencilDown = false
    private var lastPencilLift: TimeInterval?
    private var lastTyping: TimeInterval?

    mutating func pencilDidTouch() { isPencilDown = true }

    mutating func pencilDidLift(at time: TimeInterval) {
        isPencilDown = false
        lastPencilLift = time
    }

    mutating func typingDidHappen(at time: TimeInterval) { lastTyping = time }

    func isPencilWriting(at time: TimeInterval) -> Bool {
        isPencilDown || lastPencilLift.map { time - $0 <= Self.pencilLingeringSeconds } == true
    }

    func isTyping(at time: TimeInterval) -> Bool {
        lastTyping.map { time - $0 <= Self.typingLingeringSeconds } == true
    }

    func isBusy(at time: TimeInterval) -> Bool { isPencilWriting(at: time) || isTyping(at: time) }
}

/// Decides whether a hint may show, and remembers which did. It shows nothing itself
/// (`InteractionHints` does).
@MainActor
final class InteractionHintCoordinator {
    /// The preference holding the raw names of the hints already shown.
    static let shownHintsKey = "GraphiteInteractionHintsShown"
    /// Set once Apple Pencil touched or hovered over a page, so a PDF opened later can teach it.
    static let pencilSeenKey = "GraphiteInteractionHintsPencilSeen"

    private let defaults: UserDefaults
    private let isIPad: Bool
    private let clock: any ApplicationClock
    private(set) var activity = InteractionHintActivity()
    /// The hint shown since the app started, if any: one a session.
    private(set) var hintShownThisSession: InteractionHint?

    /// - Parameters:
    ///   - defaults: Where the shown hints are kept.
    ///   - isIPad: Hints are the iPad's: a phone and the Mac never show one.
    ///   - clock: The clock that times the hands' activity; a test moves its own.
    init(defaults: UserDefaults = .standard, isIPad: Bool, clock: any ApplicationClock = LiveApplicationClock()) {
        self.defaults = defaults
        self.isIPad = isIPad
        self.clock = clock
    }

    var shownHints: Set<InteractionHint> {
        Set((defaults.stringArray(forKey: Self.shownHintsKey) ?? []).compactMap(InteractionHint.init(rawValue:)))
    }

    var hasSeenPencil: Bool { defaults.bool(forKey: Self.pencilSeenKey) }

    func pencilWasSeen() {
        if !hasSeenPencil { defaults.set(true, forKey: Self.pencilSeenKey) }
    }

    /// Whether `hint` may show now: on an iPad, not shown before, none yet this session, and
    /// neither Apple Pencil nor the keyboard in use.
    func canShow(_ hint: InteractionHint) -> Bool { isPending(hint) && !activity.isBusy(at: clock.now.totalSeconds) }

    /// Whether `hint` would show if the person's hands were quiet: on an iPad, not shown before,
    /// none yet this session. A hint that is pending waits for the quiet and tries again.
    func isPending(_ hint: InteractionHint) -> Bool {
        isIPad && hintShownThisSession == nil && !shownHints.contains(hint)
    }

    /// Records that `hint` is on the screen: it never shows again, and no other shows this session.
    func didShow(_ hint: InteractionHint) {
        hintShownThisSession = hint
        defaults.set((shownHints.union([hint])).map(\.rawValue).sorted(), forKey: Self.shownHintsKey)
    }

    /// The person used what `hint` teaches, so it never shows. A hint not shown does not
    /// use up the session's one.
    func didLearn(_ hint: InteractionHint) {
        defaults.set(shownHints.union([hint]).map(\.rawValue).sorted(), forKey: Self.shownHintsKey)
    }

    /// Settings › Show Hints Again: every hint may show once more, the first at once.
    func showAgain() {
        defaults.removeObject(forKey: Self.shownHintsKey)
        hintShownThisSession = nil
    }

    func pencilDidTouch() {
        pencilWasSeen()
        activity.pencilDidTouch()
    }

    func pencilDidLift() { activity.pencilDidLift(at: clock.now.totalSeconds) }

    func typingDidHappen() { activity.typingDidHappen(at: clock.now.totalSeconds) }
}

/// Whether a pointer that moved over a note's links passed one without resting on it, the moment
/// to say that resting shows the note, or saw its card, after which it needs no hint.
struct InteractionHintLinkPassOver: Equatable {
    enum Outcome: Equatable {
        /// The pointer left a link before its card showed; the link's frame, in window coordinates.
        case passedOver(frame: CGRect)
        /// The pointer rested on a link long enough for its card: the person has used the preview.
        case sawPreview
    }

    private var linkFrame: CGRect?
    private var sawCard = false

    /// The pointer moved. `linkFrame` is the link it is on, nil away from links; `isCardShown`
    /// is whether that link's card is on the screen.
    mutating func pointerMoved(overLinkAt linkFrame: CGRect?, isCardShown: Bool) -> Outcome? {
        if let linkFrame {
            self.linkFrame = linkFrame
            if isCardShown { sawCard = true }
            return nil
        }
        // A card still shown as the pointer leaves was shown for the link it left.
        if isCardShown, self.linkFrame != nil { sawCard = true }
        return pointerLeftLink()
    }

    /// The pointer left the note, or the link.
    mutating func pointerLeftLink() -> Outcome? {
        defer {
            linkFrame = nil
            sawCard = false
        }
        guard let linkFrame else { return nil }
        return sawCard ? .sawPreview : .passedOver(frame: linkFrame)
    }
}

/// Whether a hovering Pencil stays still: the hint shows after it has stayed within a few points
/// for a moment, not while it moves across the page.
struct InteractionHintRestDetector: Equatable {
    /// How long the Pencil stays still before the hint shows.
    static let restSeconds: TimeInterval = 0.6
    /// How far it may drift and still be still, in points.
    static let tolerancePoints: CGFloat = 10

    private var restPoint: CGPoint?

    /// The Pencil hovers at `point`; true when it moved beyond the tolerance from where it
    /// rested (or began), so the wait starts again.
    mutating func hover(to point: CGPoint) -> Bool {
        if let restPoint, hypot(point.x - restPoint.x, point.y - restPoint.y) <= Self.tolerancePoints { return false }
        restPoint = point
        return true
    }

    mutating func reset() { restPoint = nil }
}

extension Duration {
    /// The duration in seconds, which the hands' activity is timed in.
    var totalSeconds: TimeInterval { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
