/**
 * File: TouchUndoSettingsSection.swift
 * ------------------------------------
 * Layer: UI
 * Description: Settings › Drawings › "Tap with Two Fingers to Undo", on the iPad: the switch for undoing and redoing by
 *              tapping a PDF, a notebook or a drawing with fingers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import SwiftUI

/// The switch for `TouchUndoTaps`, read as fingers land (`TouchUndoPreference`), so it applies at once.
struct TouchUndoSettingsSection: View {
    @AppStorage(TouchUndoPreference.key) private var undoesWithTwoFingers = true

    var body: some View {
        Section {
            Toggle("Tap with Two Fingers to Undo", isOn: $undoesWithTwoFingers)
        } footer: {
            Text("""
                On PDFs, notebooks and drawings, tap with two fingers to undo and with three fingers to redo, while Apple \
                Pencil stays in your other hand. A tap that scrolls or zooms, or one while the Pencil is on the page, does nothing.
                """)
                .formFooterAlignment()
        }
    }
}
