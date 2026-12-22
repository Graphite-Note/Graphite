/**
 * File: OptionalNameFocus.swift
 * -----------------------------
 * Layer: UI
 * Description: Focuses the name of a sheet that has a name ready (a new notebook, a new template) when a keyboard is
 *              attached. Without one the on-screen keyboard would cover the papers or the page the sheet is for.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import GameController
#endif

/// Focuses a field as its sheet appears, only where typing needs no on-screen keyboard.
struct OptionalNameFocus: ViewModifier {
    let isHardwareKeyboardAttached: () -> Bool
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onAppear { if isHardwareKeyboardAttached() { isFocused = true } }
    }

    static func isKeyboardAttached() -> Bool {
        #if canImport(UIKit)
        GCKeyboard.coalesced != nil
        #else
        true
        #endif
    }
}

extension View {
    /// Focuses this name field as its sheet appears while a hardware keyboard is attached.
    func focusedWithHardwareKeyboard() -> some View {
        modifier(OptionalNameFocus(isHardwareKeyboardAttached: OptionalNameFocus.isKeyboardAttached))
    }
}
