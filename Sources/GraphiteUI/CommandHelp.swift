/**
 * File: CommandHelp.swift
 * -----------------------
 * Layer: UI
 * Description: The tooltip of an icon-only control: its name and, where it runs a command, the command's shortcut in the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

extension View {
    /// The control's name as its tooltip, with the shortcut of the command it runs as the vault has it now
    /// ("Back (⌘[)"), so a shortcut changed in Settings › Keyboard Shortcuts shows here too.
    func help(_ title: String, command: GraphiteCommand) -> some View {
        modifier(CommandHelp(title: title, command: command))
    }
}

/// Reads the window's shortcuts (`VaultKeyboardShortcuts`, put in the environment by the root view).
struct CommandHelp: ViewModifier {
    let title: String
    let command: GraphiteCommand
    @Environment(VaultKeyboardShortcuts.self) private var keyboardShortcuts: VaultKeyboardShortcuts?

    func body(content: Content) -> some View {
        content.help(Self.text(title: title, shortcut: keyboardShortcuts?.shownShortcut(for: command)))
    }

    /// "Back (⌘[)", or the name alone where the command has no shortcut.
    static func text(title: String, shortcut: String?) -> String {
        guard let shortcut else { return title }
        return "\(title) (\(shortcut))"
    }
}
