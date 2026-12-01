/**
 * File: PhoneNoteMenuWritingEntries.swift
 * ---------------------------------------
 * Layer: UI
 * Description: The phone note menu's Format, Insert, Draw and Page Width: the same entries whether the note is
 *              written or read, greyed while it is read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// Format, Insert, Draw and Page Width in a phone note's ••• menu. The menu keeps the same entries in every view, so
/// nothing moves when the note switches between reading and writing: while the note is read Format, Insert and Draw
/// are greyed. A submenu cannot be greyed in the system's menu, so they stand there as greyed entries of their own.
/// Narrow and Wide are named "Page Width", under one entry, instead of two rows that did not say what they set.
struct PhoneNoteMenuWritingEntries<FormatEntries: View, InsertEntries: View, DrawEntry: View>: View {
    let isEditing: Bool
    /// The switch over the changes the picker keeps: `WorkspaceModel.lineWidthBinding(changes:)`.
    let lineWidth: @MainActor (VaultSettingsChanges) -> Binding<NoteLineWidth>
    @ViewBuilder let format: () -> FormatEntries
    @ViewBuilder let insert: () -> InsertEntries
    /// Draw, Edit Drawing or Draw on Image; nothing while Drawings is off.
    @ViewBuilder let draw: () -> DrawEntry

    var body: some View {
        Section {
            if isEditing {
                Menu("Format", systemImage: "textformat") { format() }
                Menu("Insert", systemImage: "paperclip") { insert() }
                draw()
            } else {
                Button("Format", systemImage: "textformat") {}.disabled(true)
                Button("Insert", systemImage: "paperclip") {}.disabled(true)
                draw().disabled(true)
            }
            NoteLineWidthPicker(title: NoteLineWidth.pageWidthTitle, lineWidth: lineWidth).pickerStyle(.menu)
        }
    }
}
