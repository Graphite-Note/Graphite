/**
 * File: MacScrollGesture.swift
 * ----------------------------
 * Layer: UI
 * Description: Which scrolls of a window belong to a view that watches them: those begun over it, with their momentum.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit

/// The scroll under way in a window, for a view that watches the window's scrolls. A scroll belongs to what it began over:
/// the fingers' further movement and the momentum after they have left the trackpad go on in the same way, whatever has
/// come under the pointer by then and whether or not ⌘ is still held.
@MainActor
struct MacScrollGesture {
    /// Whether ⌘ was held when the fingers, or the wheel, last scrolled.
    private(set) var holdsCommand = false
    /// Where the pointer was then, in the window's coordinates.
    private(set) var locationInWindow = CGPoint.zero
    private var isTaken = false

    /// Whether `event` belongs to the view. Ask for every scroll the view hears of, those of other windows included, so
    /// that a scroll begun elsewhere ends the last one here.
    /// - Parameter beginsHere: Whether the view takes a scroll that begins with `event`; asked only then.
    mutating func takes(_ event: NSEvent, beginsHere: () -> Bool) -> Bool {
        guard event.momentumPhase.isEmpty else { return isTaken }
        holdsCommand = event.modifierFlags.contains(.command)
        locationInWindow = event.locationInWindow
        // A wheel's scroll has no phase: each notch stands alone. Fingers may rest before they scroll.
        let phase = event.phase
        if phase.isEmpty || phase.contains(.mayBegin) || phase.contains(.began) { isTaken = beginsHere() }
        return isTaken
    }
}
#endif
