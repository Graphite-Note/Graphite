/**
 * File: HeldKeysAtTouch.swift
 * ---------------------------
 * Layer: UI
 * Description: The keyboard's modifier keys held when a finger or the pointer last touched a view on the iPad, for
 *              a SwiftUI tap that acts differently with ⌘ held, which SwiftUI's taps cannot tell on iOS.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// The modifier keys held when a touch last began on a view. SwiftUI's `Gesture.modifiers(_:)` is
/// not available on iOS, so a tap there cannot tell a ⌘-tap from a tap; UIKit's touch events can.
/// The view keeps one of these and reads it in its tap's action, which runs as the touch ends.
@MainActor
final class HeldKeysAtTouch {
    /// The keys held when the last touch began, as SwiftUI names them; empty with no keyboard.
    private(set) var modifiers: EventModifiers = []

    /// Records the keys a touch event carries.
    func record(_ flags: UIKeyModifierFlags) {
        modifiers = Self.eventModifiers(of: flags)
    }

    /// The keys held, as SwiftUI names them.
    static func eventModifiers(of flags: UIKeyModifierFlags) -> EventModifiers {
        var modifiers: EventModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.alternate) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }
}

/// A recognizer that never recognizes: it notes the keys held as each touch begins, then fails at
/// once, so every other gesture of the view (its tap, its menu, a drag) goes on as before.
final class HeldKeysRecognizer: UIGestureRecognizer {
    var heldKeys: HeldKeysAtTouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        heldKeys?.record(event.modifierFlags)
        state = .failed
    }
}

/// Puts a `HeldKeysRecognizer` on a SwiftUI view.
struct HeldKeysGesture: UIGestureRecognizerRepresentable {
    let heldKeys: HeldKeysAtTouch

    func makeUIGestureRecognizer(context: Context) -> HeldKeysRecognizer {
        let recognizer = HeldKeysRecognizer(target: nil, action: nil)
        recognizer.heldKeys = heldKeys
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: HeldKeysRecognizer, context: Context) {
        recognizer.heldKeys = heldKeys
    }
}
#endif
