/**
 * File: MarkdownTextViewHardwareKeyboard.swift
 * --------------------------------------------
 * Layer: UI
 * Description: With a hardware keyboard the iPad's note shows no bar of Graphite's: iPadOS drew the keyboard strip at the
 *              screen's bottom with no software keyboard above it. The strip comes back when the keyboard is detached.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import GameController
import UIKit

extension MarkdownTextView {
    /// On the iPad with a hardware keyboard, the text view asks for no bar above the keyboard. iPadOS then shows at most
    /// its own compact shortcut bar. The phone keeps its floating bar, whose panels stand in for the keyboard.
    var leavesOutKeyboardToolbar: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && isHardwareKeyboardAttached()
    }

    /// Asks again for the bar when a hardware keyboard is attached or detached while the note has the keyboard.
    func watchHardwareKeyboard() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hardwareKeyboardChanged), name: .GCKeyboardDidConnect, object: nil)
        center.addObserver(self, selector: #selector(hardwareKeyboardChanged), name: .GCKeyboardDidDisconnect, object: nil)
    }

    @objc private func hardwareKeyboardChanged() {
        if isFirstResponder { reloadInputViews() }
    }
}
#endif
