/**
 * File: InteractionHint.swift
 * ---------------------------
 * Layer: UI
 * Description: The four one-time hints of the iPad, each with its title and its sentence, taught at the moment
 *              the feature helps: a Pencil hovering over a note, the Pencil on a PDF, a pointer passing a link, a
 *              hardware keyboard attached.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation

/// What Apple Pencil does on a note, as the system and Graphite's setting allow it now: a hint
/// names only the gestures that work.
struct InteractionHintPencilActions: Equatable {
    /// A double tap of the Pencil starts a drawing.
    var doubleTapStartsDrawing: Bool
    /// A squeeze of Apple Pencil Pro starts a drawing (the system leaves it to the app to show tools).
    var squeezeStartsDrawing: Bool

    /// Whether there is a gesture to teach: a Pencil whose double tap is ignored teaches nothing.
    var hasGesture: Bool { doubleTapStartsDrawing }
}

/// A hint, in plain words: a title and one sentence. Each shows once for the person, on the iPad only.
enum InteractionHint: String, CaseIterable, Sendable {
    /// A Pencil hovering still over a note: double tap or squeeze to draw at this line.
    case pencilDrawsHere
    /// The first PDF with an Apple Pencil: it writes on the page at once, even in Reading.
    case pencilWritesOnPages
    /// A pointer that passed a link without resting on it: resting shows the note.
    case pointerPreviewsLinks
    /// A hardware keyboard attached: holding ⌘ lists the shortcuts.
    case keyboardShortcuts

    var title: String {
        switch self {
        case .pencilDrawsHere: "Draw right here"
        case .pencilWritesOnPages: "Just write"
        case .pointerPreviewsLinks: "Preview a link"
        case .keyboardShortcuts: "Keyboard shortcuts"
        }
    }

    /// The hint's one sentence. The Pencil's own hint names the squeeze only while the squeeze draws.
    func message(pencilActions: InteractionHintPencilActions = InteractionHintPencilActions(doubleTapStartsDrawing: true,
                                                                                            squeezeStartsDrawing: false)) -> String {
        switch self {
        case .pencilDrawsHere:
            pencilActions.squeezeStartsDrawing
                ? "Double-tap or squeeze your Apple Pencil to start a drawing at this line."
                : "Double-tap your Apple Pencil to start a drawing at this line."
        case .pencilWritesOnPages: "Your Apple Pencil writes on the page straight away, even in Reading."
        case .pointerPreviewsLinks: "Rest the pointer on a link to see the note."
        case .keyboardShortcuts: "Hold ⌘ to see Graphite’s shortcuts."
        }
    }
}
