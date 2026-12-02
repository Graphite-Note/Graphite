/**
 * File: PaletteRanking.swift
 * --------------------------
 * Layer: UI
 * Description: How the quick switcher orders the files it found and how the command palette orders its commands: by how
 *              well the typed letters match, with what was used often and lately (`Frecency`) ahead of what was not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

enum PaletteRanking {
    /// What a file among the ten opened last adds to a match, as Obsidian ranks them; the frecency adds more or less on top.
    static let recentFileBoost = 1.5

    /// The matches in the order the quick switcher lists them: by tier, then by score plus what the file's use adds. Matches that
    /// rank the same stay in the order they came. Generic over the index's match type, which only gives its path, tier and score.
    static func rankedFileMatches<Match>(_ matches: [Match], path: KeyPath<Match, VaultPath>, tier: KeyPath<Match, Int>, score: KeyPath<Match, Double>,
                                         recentPaths: Set<VaultPath>, frecency: Frecency, at date: Date) -> [Match] {
        let ranked = matches.enumerated().map { position, match in
            let boost = (recentPaths.contains(match[keyPath: path]) ? recentFileBoost : 0) + frecency.boost(of: match[keyPath: path].rawValue, at: date)
            return (position: position, match: match, score: match[keyPath: score] + boost)
        }
        return ranked.sorted { left, right in
            if left.match[keyPath: tier] != right.match[keyPath: tier] { return left.match[keyPath: tier] < right.match[keyPath: tier] }
            if left.score != right.score { return left.score > right.score }
            return left.position < right.position
        }.map(\.match)
    }

    /// The commands whose names match `query` with the match, best first; with nothing typed, every command: the ones used
    /// most and lately first, then the ones the older list of recent commands holds, then the rest in their own order.
    /// With a `context` (the phone's `>`), nothing typed lists first the commands for what is in front, as `PaletteCommandContext`
    /// groups them, and each group by use. A typed query ranks as before.
    static func orderedCommands(_ commands: [PaletteCommand], matching query: String, legacyRecentIdentifiers: [String], frecency: Frecency,
                                at date: Date, context: PaletteCommandContext? = nil) -> [(command: PaletteCommand, match: FuzzyMatcher.Match?)] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        if trimmedQuery.isEmpty {
            let legacyRecent = legacyRecentIdentifiers.compactMap { identifier in commands.first { command in command.id == identifier } }
            let others = commands.filter { command in !legacyRecentIdentifiers.contains(command.id) }
            let baseOrder = legacyRecent + others
            let byIdentifier = Dictionary(baseOrder.map { command in (command.id, command) }, uniquingKeysWith: { first, _ in first })
            let groups = context?.groups(of: baseOrder.map(\.id)) ?? [baseOrder.map(\.id)]
            return groups.flatMap { identifiers in frecency.ordered(identifiers, at: date) }.compactMap { identifier in byIdentifier[identifier] }
                .map { command -> (command: PaletteCommand, match: FuzzyMatcher.Match?) in (command, nil) }
        }
        let matched = commands.enumerated().compactMap { position, command in
            FuzzyMatcher.match(trimmedQuery, in: command.title).map { match in
                (position: position, command: command, match: match, score: match.score + frecency.boost(of: command.id, at: date))
            }
        }
        return matched.sorted { left, right in
            left.score != right.score ? left.score > right.score : left.position < right.position
        }.map { entry -> (command: PaletteCommand, match: FuzzyMatcher.Match?) in (entry.command, entry.match) }
    }
}
