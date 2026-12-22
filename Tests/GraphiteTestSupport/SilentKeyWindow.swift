/**
 * File: SilentKeyWindow.swift
 * ---------------------------
 * Layer: Tests
 * Description: A window that keeps the keys nothing in it answers, where AppKit's own plays the alert sound
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit

/// A window for tests that press keys. A key no view answers, as Escape in a text field, reaches the window as a command,
/// and `NSWindow` plays the alert sound for it on the machine that runs the tests. This one notes the command instead.
public final class SilentKeyWindow: NSWindow {
    /// The commands no responder answered, in the order they came.
    public private(set) var unansweredCommands: [Selector] = []

    override public func doCommand(by selector: Selector) {
        if responds(to: selector) {
            super.doCommand(by: selector)
        } else {
            unansweredCommands.append(selector)
        }
    }

    override public func noResponder(for eventSelector: Selector) {
        unansweredCommands.append(eventSelector)
    }
}
#endif
