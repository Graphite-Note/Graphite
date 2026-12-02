/**
 * File: KeyboardBarSettingsPage.swift
 * -----------------------------------
 * Layer: UI
 * Description: Settings › Editor › Keyboard Bar on the iPhone: the bar's buttons in order, dragged to reorder,
 *              removed to hide them and added back from the hidden ones, as Obsidian's Mobile toolbar setting.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import SwiftUI

/// The keyboard bar's buttons: the shown ones in the bar's order, each dragged by its handle to a
/// new place or removed to hide it, then the hidden ones, each added back at the end of the bar.
/// Add stays first and Hide Keyboard last; they are not listed.
struct KeyboardBarSettingsPage: View {
    @Bindable var preferences: KeyboardBarPreferences
    /// True where the page is a sheet of its own, opened by a long press on the bar.
    var showsDoneButton = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            shownSection
            hiddenSection
            if preferences.layout != .standard {
                Section {
                    Button("Restore Standard Buttons") {
                        withAnimation(GraphiteMotion.animation(for: .control)) { preferences.layout = .standard }
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Keyboard Bar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if showsDoneButton { Button("Done") { dismiss() } } }
    }

    private var shownSection: some View {
        Section {
            ForEach(preferences.layout.shownItems) { item in itemLabel(item) }
                .onMove { source, destination in preferences.layout.move(fromOffsets: source, toOffset: destination) }
                .onDelete { offsets in
                    for item in offsets.map({ offset in preferences.layout.shownItems[offset] }) { preferences.layout.hide(item) }
                }
        } header: {
            Text("In the Bar")
        } footer: {
            Text("Drag a button by its handle to move it. Add is always first and Hide Keyboard always last; a button for a list, a "
                + "table or a link appears in its own place before Hide Keyboard when the cursor is in one. Hold Undo for Redo. "
                + "Kept on this device.")
        }
    }

    @ViewBuilder private var hiddenSection: some View {
        if !preferences.layout.hiddenItems.isEmpty {
            Section("Not in the Bar") {
                ForEach(preferences.layout.hiddenItems) { item in
                    Button {
                        withAnimation(GraphiteMotion.animation(for: .control)) { preferences.layout.show(item) }
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                                .accessibilityHidden(true)
                            itemLabel(item)
                        }
                    }
                    .tint(.primary)
                    .accessibilityHint("Adds it at the end of the bar.")
                }
            }
        }
    }

    /// At the accessibility text sizes the name stands alone, as in Settings' lists: beside the remove button, the icon and
    /// the handle it broke "Undo" and "Heading" in the middle (checked at the largest text size, 2026-12-02).
    private func itemLabel(_ item: KeyboardBarItem) -> some View {
        Label(item.title, systemImage: item.systemImage)
            .labelStyle(SettingsRowLabelStyle(showsIcon: !dynamicTypeSize.isAccessibilitySize))
    }
}
#endif
