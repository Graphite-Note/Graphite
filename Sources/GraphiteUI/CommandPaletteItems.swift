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

    /// The commands whose names match `query`, best match first; with nothing typed, the recent commands and then the
    /// others. Running a command makes it the most recent one.
    static func items(for commands: [PaletteCommand], matching query: String, recentCommandIdentifiers: Binding<[String]>) -> [PaletteItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let ordered: [(PaletteCommand, FuzzyMatcher.Match?)]
        if trimmedQuery.isEmpty {
            let recent = recentCommandIdentifiers.wrappedValue.compactMap { identifier in commands.first { command in command.id == identifier } }
            let others = commands.filter { command in !recentCommandIdentifiers.wrappedValue.contains(command.id) }
            ordered = (recent + others).map { command in (command, nil) }
        } else {
            ordered = commands.compactMap { command in FuzzyMatcher.match(trimmedQuery, in: command.title).map { match in (command, match) } }
                .sorted { leftEntry, rightEntry in (leftEntry.1?.score ?? 0) > (rightEntry.1?.score ?? 0) }
        }
        return ordered.map { command, match in
            PaletteItem(id: command.id, title: command.title, titleHighlights: match?.matchedRanges ?? [],
                        systemImage: command.systemImage, shortcut: command.shortcut) {
                var identifiers = recentCommandIdentifiers.wrappedValue
                identifiers.removeAll { identifier in identifier == command.id }
                identifiers.insert(command.id, at: 0)
                if identifiers.count > maximumRecentCount { identifiers.removeLast(identifiers.count - maximumRecentCount) }
                recentCommandIdentifiers.wrappedValue = identifiers
                command.run()
            }
        }
    }
}
