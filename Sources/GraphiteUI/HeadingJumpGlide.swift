/**
 * File: HeadingJumpGlide.swift
 * ----------------------------
 * Layer: UI
 * Description: When a jump to a heading or a match glides in the iPad's and iPhone's note editor, as it does in the
 *              reading view, so the way it went is seen: asked for in a note already on screen. Opening a note, coming
 *              back to it and a new width stay where they land at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import CoreGraphics
import Foundation

struct HeadingJumpGlide: Equatable {
    /// How long a note is on screen before a jump in it glides: a link to a heading of another note opens that note
    /// at the heading.
    static let secondsOnScreenBeforeGliding: TimeInterval = 0.5
    /// The longest a glide counts as under way, should the scroll view never say that it ended.
    static let longestGlideSeconds: TimeInterval = 0.6

    private var arrivedAtUptime: TimeInterval?
    private var startedAtUptime: TimeInterval?

    /// The note's view came onto the screen.
    mutating func noteCameOnScreen(atUptime uptime: TimeInterval) { arrivedAtUptime = uptime }

    /// Whether a jump asked for now glides.
    func allowsGlide(atUptime uptime: TimeInterval) -> Bool {
        arrivedAtUptime.map { arrival in uptime - arrival >= Self.secondsOnScreenBeforeGliding } ?? false
    }

    mutating func begin(atUptime uptime: TimeInterval) { startedAtUptime = uptime }

    /// The glide ended, or the person took hold of the note.
    mutating func end() { startedAtUptime = nil }

    func isUnderWay(atUptime uptime: TimeInterval) -> Bool {
        startedAtUptime.map { start in uptime - start < Self.longestGlideSeconds } ?? false
    }

    /// Where a glide over more than a screen starts, one screen before its target; nil when the target is near enough
    /// to glide to from where the view is. Gliding the whole way would lay out every line it passes.
    static func approachOffset(from current: CGFloat, to target: CGFloat, viewportHeight: CGFloat) -> CGFloat? {
        guard viewportHeight > 0, abs(target - current) > viewportHeight else { return nil }
        return target > current ? target - viewportHeight : target + viewportHeight
    }
}
