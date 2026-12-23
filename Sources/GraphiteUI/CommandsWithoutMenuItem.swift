/**
 * File: CommandsWithoutMenuItem.swift
 * -----------------------------------
 * Layer: UI
 * Description: Which commands the menu bar's "Commands with Shortcuts" lists: those with a shortcut and no menu item of their own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import GraphiteCore

extension GraphiteCommands {
    /// Whether a command the palette lists has a shortcut only a menu item can make work.
    static func needsMenuItem(_ commandIdentifier: String?) -> Bool {
        guard let commandIdentifier else { return false }
        guard let command = GraphiteCommand(rawValue: commandIdentifier) else { return true }
        if case .commandsMenu = command.binding { return true }
        return false
    }

    /// Whether a command without a menu item of its own, or a plugin's, has a shortcut.
    static func hasCommandWithShortcut(in table: KeyboardShortcutTable, pluginCommands: [CommunityPluginCommand]) -> Bool {
        pluginCommands.contains { command in !table.combinations(for: command.id).isEmpty }
            || GraphiteCommand.allCases.contains { command in needsMenuItem(command.identifier) && !table.combinations(for: command.identifier).isEmpty }
    }
}
