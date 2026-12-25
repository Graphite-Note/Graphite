/**
 * File: GraphiteCommandsFirstItems.swift
 * --------------------------------------
 * Layer: UI
 * Description: When the menus of the iPhone and the iPad get their items, and the items of theirs that print and open Settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import SwiftUI

#if canImport(UIKit)
/// Remembers that a window had its actions. The menus ask it as they are built, so it changes nothing they are built from.
@MainActor final class FirstWindowActions {
    private var came = false

    func haveCome(with actions: WorkspaceMenuActions?) -> Bool {
        if actions != nil { came = true }
        return came
    }
}

/// The Mac's Settings scene has an item of its own.
struct SettingsMenuItem: View {
    let show: () -> Void
    let shortcut: KeyboardShortcut?

    var body: some View {
        Button("Settings…", action: show).keyboardShortcut(shortcut)
    }
}
#endif

/// Export as PDF and Print, for the note in front.
struct PrintMenuItems: View {
    let export: NotePDFExportAction?
    let hasNote: Bool
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button("Export as PDF…") { export?.start(nil, .save) }
            .keyboardShortcut(shortcut(.exportToPDF))
            .disabled(export == nil || !hasNote)
        Button("Print…") { export?.start(nil, .print) }
            .keyboardShortcut(shortcut(.printNote))
            .disabled(export == nil || !hasNote)
    }
}
