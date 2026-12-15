/**
 * File: ThreeFingerEditingGestures.swift
 * --------------------------------------
 * Layer: UI
 * Description: iPadOS's three-finger editing gestures (double-tap to undo, swipe to undo and redo, pinch to copy and
 *              paste) in notes, PDFs, drawings and canvas boards: refused for a hand resting while Apple Pencil writes,
 *              and turned off in Settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import Foundation

/// iPadOS's three-finger editing gestures: a double tap undoes, a swipe left or right undoes or redoes, a pinch copies
/// and pastes. A hand resting on the screen while Apple Pencil writes touches it in three places or more, and landing
/// twice it undid the writing (reported by the owner on 2026-12-15, HUNT-422).
///
/// UIKit lets a gesture begin only when the first responder and every responder after it allow it, and asks them as
/// the gesture begins (`editingInteractionConfiguration`). When the first responder changes, UIKit also hands that
/// responder's own answer to the system with the scene's settings, where it stays until the next change. So the first
/// responder answers only the setting, and the responders around it also refuse the gestures while the Pencil writes:
/// a moment's Pencil never stays with the system.
enum ThreeFingerEditingGestures {
    /// Settings › Pencil Drawings › Double-Tap with Three Fingers to Undo (`TouchUndoSettingsSection`).
    static let preferenceKey = "GraphiteThreeFingerEditingGestures"

    /// On unless turned off in Settings. Read as each gesture begins, so a change applies to the next one.
    static func isTurnedOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preferenceKey) as? Bool ?? true
    }

    /// Whether a responder of a note, a PDF or a drawing lets the gestures begin.
    ///
    /// - Parameters:
    ///   - isTurnedOn: The setting.
    ///   - isFirstResponder: Whether the responder asked is the first responder, whose answer the system keeps.
    ///   - isHandResting: Whether fingers landing now are a hand resting while Apple Pencil writes, by palm
    ///     rejection's own rule (`PalmRejection.isHandResting`): it is on, and the Pencil touches the screen, hovers
    ///     over it or has just left it.
    static func allowsGestures(isTurnedOn: Bool, isFirstResponder: Bool, isHandResting: Bool) -> Bool {
        guard isTurnedOn else { return false }
        return isFirstResponder || !isHandResting
    }
}

#if canImport(UIKit)
import UIKit

extension ThreeFingerEditingGestures {
    /// What a responder of a note, a PDF or a drawing answers UIKit (`allowsGestures`).
    @MainActor
    static func configuration(answeredBy responder: UIResponder, defaults: UserDefaults = .standard) -> UIEditingInteractionConfiguration {
        let isHandResting = PalmRejection.isHandResting(isPalmRejectionOn: PalmRejectionPreference.isOn(in: defaults), isWriting: true,
                                                        isPencilActive: PencilActivity.isActive(at: PencilActivity.now))
        let allows = allowsGestures(isTurnedOn: isTurnedOn(in: defaults), isFirstResponder: responder.isFirstResponder, isHandResting: isHandResting)
        return allows ? .default : .none
    }
}

// Every first responder of a note, a PDF, a drawing or a canvas board is one of these views or sits in one: the note's
// text view (and the tables and drawings in it), the PDF view (PDFKit's document view, the Pencil's host, the text boxes
// and the lasso's selection on its pages), the canvases (the drawing editor's host and the lasso's selection) and the
// canvas board's history responder.

extension MarkdownTextView {
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        ThreeFingerEditingGestures.configuration(answeredBy: self)
    }
}

extension GraphitePDFDisplayView {
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        ThreeFingerEditingGestures.configuration(answeredBy: self)
    }
}

extension HistoryCanvasView {
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        ThreeFingerEditingGestures.configuration(answeredBy: self)
    }
}

extension PencilToolPickerHostView {
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        ThreeFingerEditingGestures.configuration(answeredBy: self)
    }
}

extension HistoryResponderView {
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        ThreeFingerEditingGestures.configuration(answeredBy: self)
    }
}
#endif
