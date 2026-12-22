/**
 * File: PointerMoveThrottle.swift
 * -------------------------------
 * Layer: UI
 * Description: Which of the pointer's moves are looked at, when they come faster than they can be seen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import CoreGraphics
import Foundation

/// A mouse reports up to a thousand moves a second, and finding what lies under each costs a hit test and layout.
/// One move in `shortestInterval` is looked at; the last one of a run always is, once the interval is over.
struct PointerMoveThrottle {
    /// Two frames of a 60 Hz display.
    static let shortestInterval: TimeInterval = 1.0 / 30

    enum Outcome: Equatable {
        /// Look at this place now.
        case handleNow
        /// The place is kept: ask `takeWaitingPlace` after this long.
        case handleAfter(TimeInterval)
        /// The place is kept, and the wait for it already runs.
        case alreadyWaiting
    }

    private var lastHandledTimestamp: TimeInterval?
    private var waitingPlace: CGPoint?
    /// When the waiting place is due.
    private var dueTimestamp: TimeInterval?

    /// The pointer moved to `place` at `timestamp` (an event's: seconds since the system started).
    mutating func pointerMoved(to place: CGPoint, timestamp: TimeInterval) -> Outcome {
        if waitingPlace != nil {
            waitingPlace = place
            return .alreadyWaiting
        }
        if let lastHandledTimestamp, timestamp >= lastHandledTimestamp, timestamp - lastHandledTimestamp < Self.shortestInterval {
            waitingPlace = place
            let due = lastHandledTimestamp + Self.shortestInterval
            dueTimestamp = due
            return .handleAfter(due - timestamp)
        }
        lastHandledTimestamp = timestamp
        return .handleNow
    }

    /// The pointer's latest place once the wait is over; nil when it left the view meanwhile.
    mutating func takeWaitingPlace() -> CGPoint? {
        guard let place = waitingPlace else { return nil }
        waitingPlace = nil
        lastHandledTimestamp = dueTimestamp
        return place
    }

    /// Typing, scrolling or Escape came after the waiting move: it is not looked at any more, the next move is.
    mutating func dropWaitingPlace() {
        waitingPlace = nil
    }

    /// The pointer left: nothing is looked at any more.
    mutating func pointerLeft() {
        waitingPlace = nil
        lastHandledTimestamp = nil
    }
}
