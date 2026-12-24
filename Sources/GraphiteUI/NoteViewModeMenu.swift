/**
 * File: NoteViewModeMenu.swift
 * ----------------------------
 * Layer: UI
 * Description: A note's three views as one button with a menu, where the system stands the bars on the side.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// `NoteViewModeControl` for a side column: an item of one symbol's width, as the three icons side by side do not fit in
/// the column and take a row of their own above the note, 58 of iPhone Duo's 678 points closed and 669 open. The symbol
/// is the view in use; the menu names the three, in the control's order.
struct NoteViewModeMenu: View {
    let mode: NoteViewMode
    let choose: (NoteViewMode) -> Void
    /// How many times a view was chosen here, which the haptic follows, as the control's does.
    @State private var chosenViewCount = 0

    var body: some View {
        let shownSegment = NoteViewModeSegment.segment(for: mode)
        Menu {
            Picker("View", selection: Binding(get: { mode }, set: select)) {
                ForEach(NoteViewModeSegment.all) { segment in
                    Label(segment.title, systemImage: segment.symbolName).tag(segment.mode)
                }
            }
            .pickerStyle(.inline)
            // The menu's own list says what it is about; a heading over three views adds a line.
            .labelsHidden()
        } label: {
            Label("View", systemImage: shownSegment.symbolName)
        }
        .accessibilityValue(shownSegment.title)
        .accessibilityIdentifier("noteViewModeMenu")
        .sensoryFeedback(HapticMoment.selection.sensoryFeedback, trigger: chosenViewCount)
    }

    private func select(_ newMode: NoteViewMode) {
        guard newMode != mode else { return }
        chosenViewCount += 1
        choose(newMode)
    }
}
