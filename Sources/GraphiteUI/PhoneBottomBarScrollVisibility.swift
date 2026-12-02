/**
 * File: PhoneBottomBarScrollVisibility.swift
 * ------------------------------------------
 * Layer: UI
 * Description: Whether the phone's bottom bar hides while a document scrolls: down hides it, up brings it back,
 *              decided from the scroll's speed and distance with hysteresis; the document's end brings it back too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import CoreGraphics
import Foundation

/// Reads the intent of a scroll from its motion, as Safari's bar does: a scroll down that is both deliberate (fast
/// enough) and long enough hides the bar; a scroll up brings it back sooner, so the way back is always easy. The two
/// directions use different thresholds and a direction change starts the distance again, so a slow wobble never makes
/// the bar flicker. Near the top the bar always shows, and at the end it comes back, as Safari's does at the end of a
/// page: there is nothing more to read under it. Offsets past either end (the rubber band) are ignored, so the
/// bounce back from the end does not count as a scroll up.
struct PhoneBottomBarScrollVisibility: Equatable {
    /// Whether the scroll hid the bar.
    private(set) var isHidden = false
    private var lastOffset: CGFloat?
    private var lastTime: TimeInterval?
    /// The scroll's speed in points per second, down positive, averaged over about 1/24 s as the home bar reads a finger.
    private(set) var velocity: CGFloat = 0
    /// How far the scroll has gone in its present direction, down positive.
    private(set) var travel: CGFloat = 0

    /// Above this offset the bar always shows.
    static let topRevealOffset: CGFloat = 24
    /// Within this distance of the furthest offset the end is reached, and the bar shows.
    static let endRevealDistance: CGFloat = 4
    /// A scroll down hides the bar once it went this far at this speed.
    static let hideTravel: CGFloat = 36
    static let hideVelocity: CGFloat = 140
    /// A scroll up brings the bar back once it went this far at this speed, or at any speed past `slowShowTravel`.
    static let showTravel: CGFloat = 24
    static let showVelocity: CGFloat = 90
    static let slowShowTravel: CGFloat = 140
    /// The span the speed is averaged over.
    static let velocityAveragingSeconds: TimeInterval = 1.0 / 24.0

    /// Takes the scroll view's new offset. `maximumOffset` is the furthest offset its content reaches.
    mutating func scrolled(to offset: CGFloat, maximumOffset: CGFloat, at time: TimeInterval) {
        defer { lastOffset = offset; lastTime = time }
        if offset <= Self.topRevealOffset {
            isHidden = false
            travel = 0
            velocity = 0
            return
        }
        // The end, or the rubber band past it, which a fling to the end passes through before it rests there.
        if offset >= maximumOffset - Self.endRevealDistance {
            isHidden = false
            travel = 0
            return
        }
        guard let lastOffset, let lastTime, offset <= max(maximumOffset, 0), lastOffset <= max(maximumOffset, 0) else { return }
        let elapsed = max(time - lastTime, 0.001)
        let distance = offset - lastOffset
        guard distance != 0 else { return }
        let weight = CGFloat(min(elapsed / Self.velocityAveragingSeconds, 1))
        velocity += (distance / CGFloat(elapsed) - velocity) * weight
        travel = (travel >= 0) == (distance >= 0) ? travel + distance : distance
        if !isHidden, travel >= Self.hideTravel, velocity >= Self.hideVelocity {
            isHidden = true
        } else if isHidden, -travel >= Self.slowShowTravel || (-travel >= Self.showTravel && -velocity >= Self.showVelocity) {
            isHidden = false
        }
    }

    /// Starts over for another scroll view: the next offset is the first one again.
    mutating func beginWatchingAnotherScrollView() {
        lastOffset = nil
        lastTime = nil
        travel = 0
        velocity = 0
    }

    /// The bar is back after leaving for the keyboard (or a document that needed the bottom edge): it shows, whatever
    /// the scroll decided before it left, and the next offset starts afresh. True when the scroll had hidden it.
    mutating func barReturned() -> Bool {
        let wasHidden = isHidden
        reset()
        return wasHidden
    }

    /// Shows the bar, as when another document comes to the front.
    mutating func reset() {
        beginWatchingAnotherScrollView()
        isHidden = false
    }
}
