/**
 * File: RepeatedClick.swift
 * -------------------------
 * Layer: UI
 * Description: Tells the second click of a double click from a click of its own, for the buttons of a list whose rows
 *              move when one is pressed: the second click lands on the row that took the first one's place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
#if os(macOS)
import AppKit
#endif

/// Kept in the state of the view whose buttons ask it.
@MainActor
final class RepeatedClick {
    /// The clicks of a double click made by habit come closer together than this. Not the system's double-click time: a
    /// person can set that to seconds, and each × clicked on purpose within it would do nothing.
    static let longestGapSeconds: TimeInterval = 0.3

    /// Whether the button pressed now was pressed by the second click of a double click, whose first click pressed a button
    /// too (one that asked this, or `notePress`). Never for a third click, which is meant, nor for a key, VoiceOver or a
    /// touch. To be asked once for each press.
    func takesPress() -> Bool {
        #if os(macOS)
        isRepeated(NSApplication.shared.currentEvent)
        #else
        false
        #endif
    }

    /// For a button that is not guarded itself, but goes as it is pressed: the second click lands on what comes there.
    func notePress() { _ = takesPress() }

    #if os(macOS)
    /// When the mouse last pressed one of the view's buttons, in the time of its event.
    private var lastPressTime: TimeInterval?

    /// Only a mouse event has a click count: another event raises an exception when asked for it.
    func isRepeated(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .leftMouseDown || event.type == .leftMouseUp else { return false }
        let previousPressTime = lastPressTime
        lastPressTime = event.timestamp
        guard event.clickCount == 2, let previousPressTime else { return false }
        let gapSeconds = event.timestamp - previousPressTime
        // The same event again is no click: VoiceOver presses a button without one, and the last click is still the
        // application's current event.
        return gapSeconds > 0 && gapSeconds <= Self.longestGapSeconds
    }
    #endif
}
