/**
 * File: NoteViewModeMenuItems.swift
 * ---------------------------------
 * Layer: UI
 * Description: The View menu's three modes of a note, Reading, Live Preview and Source, named as the window's view
 *              control names them, with a checkmark on the current one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI

/// What choosing a mode in the View menu does to the note.
enum NoteViewModeMenuChoice {
    /// The mode the note takes when `mode` is chosen while it shows `current`. Reading and Source keep the toggles their
    /// shortcuts have always been (⌘E returns from Reading to the editing mode, Source returns to Live Preview);
    /// Live Preview is only ever chosen.
    static func resulting(from current: NoteViewMode, choosing mode: NoteViewMode, editingMode: EditingMode) -> NoteViewMode {
        switch mode {
        case .reading: current == .reading ? (editingMode == .source ? .source : .livePreview) : .reading
        case .livePreview: .livePreview
        case .source: current == .source ? .livePreview : .source
        }
    }

    /// The command whose shortcut a mode's item answers; Live Preview has none of its own.
    static func command(for mode: NoteViewMode) -> GraphiteCommand? {
        switch mode {
        case .reading: .toggleReadingView
        case .livePreview: nil
        case .source: .toggleSourceMode
        }
    }
}

/// The View menu's items for the three modes, dimmed while no note is in front.
struct NoteViewModeMenuItems: View {
    /// The mode of the note in front; nil while there is none.
    let currentMode: NoteViewMode?
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?
    let choose: (NoteViewMode) -> Void

    var body: some View {
        ForEach(NoteViewModeSegment.all) { segment in
            Toggle(segment.title, isOn: Binding(get: { currentMode == segment.mode }, set: { _ in choose(segment.mode) }))
                .keyboardShortcut(NoteViewModeMenuChoice.command(for: segment.mode).flatMap(shortcut))
                .disabled(currentMode == nil)
        }
    }
}
