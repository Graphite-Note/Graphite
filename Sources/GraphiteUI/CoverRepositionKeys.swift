/**
 * File: CoverRepositionKeys.swift
 * -------------------------------
 * Layer: UI
 * Description: Moves a cover's picture while it is repositioned: how far a drag, an arrow key or VoiceOver moves it, and
 *              the Mac's keyboard for it, which the arrows, Return and Escape reach until the cover is saved or let go.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI

/// Which part of a picture taller than its cover shows, from 0, its top, to 1, its bottom.
enum CoverPosition {
    /// How far an arrow key moves the picture, and with Shift.
    static let keyStepPoints: CGFloat = 8
    static let largeKeyStepPoints: CGFloat = 40
    /// VoiceOver's step, in parts of the whole way.
    static let accessibilityStep = 0.05
    /// The most a finger pulls the picture past its top or bottom.
    static let maximumPullPoints: Double = 40

    /// How far the picture is drawn past its top (positive) or bottom while a finger pulls on: a rubber band over what
    /// `position(_:movedDownBy:hiddenHeight:)` holds back.
    static func pullPoints(_ position: Double, movedDownBy points: CGFloat, hiddenHeight: CGFloat) -> Double {
        guard hiddenHeight > 0 else { return 0 }
        let requested = position - points / hiddenHeight
        let held = min(max(requested, 0), 1)
        return GestureMotion.rubberBand(overshoot: (held - requested) * hiddenHeight, ceiling: maximumPullPoints)
    }

    /// The position after the picture is pulled down by `points`, up when negative: down shows more of its top. A picture
    /// with nothing hidden stays where it is.
    static func position(_ position: Double, movedDownBy points: CGFloat, hiddenHeight: CGFloat) -> Double {
        guard hiddenHeight > 0 else { return position }
        return min(max(position - points / hiddenHeight, 0), 1)
    }

    /// The position after VoiceOver's adjustment: more shows more of the picture's bottom, as the percentage it reads grows.
    static func position(_ position: Double, adjusted direction: AccessibilityAdjustmentDirection, hiddenHeight: CGFloat) -> Double {
        guard hiddenHeight > 0 else { return position }
        switch direction {
        case .increment: return min(position + accessibilityStep, 1)
        case .decrement: return max(position - accessibilityStep, 0)
        @unknown default: return position
        }
    }
}

#if os(macOS)
import AppKit

/// Takes the keyboard while a cover is repositioned, and gives it back to the view that had it, the note's text most often.
struct CoverRepositionKeys: NSViewRepresentable {
    let isRepositioning: Bool
    /// Pulls the picture down by so many points, up when negative.
    let moveDown: (CGFloat) -> Void
    let save: () -> Void
    let cancel: () -> Void

    func makeNSView(context: Context) -> CoverRepositionKeyView { CoverRepositionKeyView() }

    func updateNSView(_ view: CoverRepositionKeyView, context: Context) { view.show(self) }
}

final class CoverRepositionKeyView: NSView {
    private var keys: CoverRepositionKeys?
    private weak var previousResponder: NSResponder?

    override var acceptsFirstResponder: Bool { keys?.isRepositioning == true }
    /// The cover's drag and buttons take the pointer.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ keys: CoverRepositionKeys) {
        let wasRepositioning = self.keys?.isRepositioning == true
        self.keys = keys
        guard keys.isRepositioning != wasRepositioning else { return }
        // After SwiftUI's update: the text that loses or gets the keyboard tells SwiftUI so.
        Task { [weak self] in self?.takeOrGiveBackKeyboard() }
    }

    private func takeOrGiveBackKeyboard() {
        guard let window else { return }
        if keys?.isRepositioning == true {
            guard window.firstResponder !== self else { return }
            let responder = window.firstResponder
            // A field's text is typed in the window's shared editor, which goes to the field that asks for it.
            let fieldEditor = (responder as? NSTextView).flatMap { textView in textView.isFieldEditor ? textView : nil }
            previousResponder = fieldEditor.map { editor in editor.delegate as? NSView } ?? responder
            window.makeFirstResponder(self)
        } else if window.firstResponder === self { // Else a click elsewhere took it.
            let isInWindow = (previousResponder as? NSView)?.window === window
            window.makeFirstResponder(isInWindow ? previousResponder : nil)
            previousResponder = nil
        }
    }

    /// The next responders are the views the cover is in, the note's text among them: a key without a use here is dropped,
    /// so that it is not typed into the note.
    override func keyDown(with event: NSEvent) {
        guard let keys, keys.isRepositioning, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return }
        let step = event.modifierFlags.contains(.shift) ? CoverPosition.largeKeyStepPoints : CoverPosition.keyStepPoints
        switch event.specialKey {
        case .upArrow: keys.moveDown(-step)
        case .downArrow: keys.moveDown(step)
        case .carriageReturn, .enter: if !event.isARepeat { keys.save() }
        default: if event.keyCode == Self.escapeKeyCode { keys.cancel() }
        }
    }

    private static let escapeKeyCode: UInt16 = 53
}
#endif
