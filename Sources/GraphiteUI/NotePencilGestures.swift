/**
 * File: NotePencilGestures.swift
 * ------------------------------
 * Layer: UI
 * Description: The Pencil interaction of a note's text view, on only while the note answers Apple Pencil's double tap and
 *              squeeze, so Apple's palette gets them the rest of the time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Turns the note's `UIPencilInteraction` on while a double tap or squeeze starts a drawing in the note, and off otherwise.
///
/// Leaving a gesture unanswered in the delegate is not enough. UIKit hands a squeeze to Apple's floating palette only when
/// no other enabled interaction is in the window. The note stays in the window under the drawing editor, so its
/// interaction, though it did nothing, kept the squeeze from the palette there. A double tap reaches both.
@MainActor
final class NotePencilGestures {
    private let interaction: UIPencilInteraction
    private lazy var presentedScreenObserver = PresentedScreenObserver(view: textView) { [weak self] in self?.update() }
    private let textView: UIView

    /// Whether the note starts a drawing on a double tap or squeeze: the setting is on and its side of the split is in use.
    var startsDrawings = false { didSet { update() } }
    /// Whether a view shows the note's text view; a hidden note's is kept without one.
    var isNoteShown = true { didSet { update() } }

    /// Whether a gesture reaches the note, and so not Apple's palette.
    var receivesGestures: Bool { interaction.isEnabled }

    init(textView: UIView, delegate: any UIPencilInteractionDelegate) {
        self.textView = textView
        interaction = UIPencilInteraction(delegate: delegate)
        interaction.isEnabled = false
        textView.addInteraction(interaction)
    }

    private func update() {
        let mayAnswer = startsDrawings && isNoteShown
        presentedScreenObserver.isObserving = mayAnswer
        interaction.isEnabled = mayAnswer && !presentedScreenObserver.isViewCovered
    }
}
#endif
