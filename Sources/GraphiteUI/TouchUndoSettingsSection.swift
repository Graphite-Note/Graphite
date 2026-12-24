/**
 * File: TouchUndoSettingsSection.swift
 * ------------------------------------
 * Layer: UI
 * Description: Settings › Drawings › "Tap with Two Fingers to Undo" and "Double-Tap with Three Fingers to Undo", on the
 *              iPad and iPhone Duo: the switches for undoing and redoing with fingers, Graphite's taps and the system's
 *              own gestures.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI

/// The switches for `TouchUndoTaps` and for the system's three-finger editing gestures (`ThreeFingerEditingGestures`), each
/// read as fingers land, so a change applies at once.
struct TouchUndoSettingsSection: View {
    @AppStorage(TouchUndoPreference.key) private var undoesWithTwoFingers = true
    @AppStorage(ThreeFingerEditingGestures.preferenceKey) private var undoesWithThreeFingers = true

    var body: some View {
        Section {
            Toggle("Tap with Two Fingers to Undo", isOn: $undoesWithTwoFingers)
            Toggle("Double-Tap with Three Fingers to Undo", isOn: $undoesWithThreeFingers)
        } footer: {
            Text("""
                On PDFs, notebooks and drawings, tap with two fingers to undo and with three fingers to redo, while Apple \
                Pencil stays in your other hand. The system's own gestures, a double tap with three fingers to undo, a swipe to \
                undo or redo and a pinch to copy and paste, also work in notes and turn on and off together. A tap that \
                scrolls or zooms does nothing, and with Palm Rejection on, neither answers a hand while Apple Pencil is at \
                the page or has just left it. Undo and Redo stay in the Pencil tools.
                """)
                .formFooterAlignment()
        }
    }
}
