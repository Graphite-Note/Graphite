/**
 * File: CommandPaletteItems.swift
 * -------------------------------
 * Layer: UI
 * Description: The rows of the command palette for a few typed letters, shared by the palette itself and by the iPhone's
 *              find field, where a first ">" turns the field into the palette.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

enum CommandPaletteItems {
    /// The most recent commands the palette remembers.
    static let maximumRecentCount = 8

    /// The commands whose names match `query`, best match first; with nothing typed, the commands used most and lately and then
    /// the others; with a `context` (the phone), the commands for what is in front first. Running a command counts one use of it
    /// (`didRun`) and makes it the most recent one.
    static func items(for commands: [PaletteCommand], matching query: String, recentCommandIdentifiers: Binding<[String]>,
                      frecency: Frecency = Frecency(), now: Date, context: PaletteCommandContext? = nil,
                      didRun: ((String) -> Void)? = nil) -> [PaletteItem] {
        let ordered = PaletteRanking.orderedCommands(commands, matching: query, legacyRecentIdentifiers: recentCommandIdentifiers.wrappedValue,
                                                     frecency: frecency, at: now, context: context)
        return ordered.map { command, match in
            PaletteItem(id: command.id, title: command.title, titleHighlights: match?.matchedRanges ?? [],
                        systemImage: command.systemImage, shortcut: command.shortcut) {
                var identifiers = recentCommandIdentifiers.wrappedValue
                identifiers.removeAll { identifier in identifier == command.id }
                identifiers.insert(command.id, at: 0)
                if identifiers.count > maximumRecentCount { identifiers.removeLast(identifiers.count - maximumRecentCount) }
                recentCommandIdentifiers.wrappedValue = identifiers
                didRun?(command.id)
                command.run()
            }
        }
    }
}
