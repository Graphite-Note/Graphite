/**
 * File: FieldKeyPress.swift
 * -------------------------
 * Layer: UI
 * Description: The keys a text field answers itself, left to the input method while it composes text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Text an input method is still composing, as Japanese, Chinese and Korean ones do.
@MainActor
enum InputMethodComposition {
    /// Whether the field with the keyboard holds such text. The arrows then choose among the method's candidates, and Tab
    /// and Escape are the method's too.
    static var isUnderWay: Bool {
        #if os(macOS)
        isUnderWay(in: NSApplication.shared.currentEvent?.window ?? NSApplication.shared.keyWindow)
        #else
        false
        #endif
    }

    #if os(macOS)
    static func isUnderWay(in window: NSWindow?) -> Bool {
        (window?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }
    #endif
}

extension View {
    /// `onKeyPress` on a text field. On the Mac SwiftUI offers a key to the field's view before the input method sees it.
    func onFieldKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
        onKeyPress(key) { InputMethodComposition.isUnderWay ? .ignored : action() }
    }

    func onFieldKeyPress(phases: KeyPress.Phases, action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
        onKeyPress(phases: phases) { press in InputMethodComposition.isUnderWay ? .ignored : action(press) }
    }
}
