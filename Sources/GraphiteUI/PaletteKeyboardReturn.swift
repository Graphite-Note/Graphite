/**
 * File: PaletteKeyboardReturn.swift
 * ---------------------------------
 * Layer: UI
 * Description: Gives the Mac's keyboard back to what had it before a palette opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import SwiftUI

/// An empty view behind a palette. As it enters the window it remembers what has the keyboard (a note, the file tree), and
/// once it has left it gives the keyboard back, unless what the palette opened took it: a palette closed with Escape left
/// the keyboard with nobody, and the note had to be clicked to type on.
struct PaletteKeyboardReturn: NSViewRepresentable {
    func makeNSView(context: Context) -> PaletteKeyboardReturnView { PaletteKeyboardReturnView() }
    func updateNSView(_ view: PaletteKeyboardReturnView, context: Context) {}
}

final class PaletteKeyboardReturnView: NSView {
    private weak var previousHolder: NSView?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        previousHolder = Self.keyboardHolder(in: window)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, let window, let previousHolder else { return }
        // After the palette's field has left the window, and after what the palette opened asked for the keyboard.
        DispatchQueue.main.async { [weak window, weak previousHolder] in
            guard let window, let previousHolder, previousHolder.window === window else { return }
            guard window.firstResponder == nil || window.firstResponder === window else { return }
            window.makeFirstResponder(previousHolder)
        }
    }

    /// The view with the keyboard; for a text field being typed in, the field rather than the editor every field shares.
    private static func keyboardHolder(in window: NSWindow) -> NSView? {
        if let fieldEditor = window.firstResponder as? NSTextView, fieldEditor.isFieldEditor { return fieldEditor.delegate as? NSView }
        return window.firstResponder as? NSView
    }
}
#endif
