/**
 * File: WorkspaceSuggestionRanking.swift
 * -------------------------------------
 * Layer: UI
 * Description: Link and tag suggestions ranked by how often and how lately each was chosen in the open vault (`Frecency`,
 *              kept by `VaultUsageStore`), and counting a chosen suggestion.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// How link and tag suggestions are ordered by use, as the emoji keyboard orders its emoji: what the person typed exactly
/// first, then the suggestions chosen often and lately, highest score first, then the rest in the order the index matched
/// them. A score below `threshold` (about one choice four days ago) no longer moves a suggestion.
enum SuggestionRanking {
    static let threshold = 0.25

    /// The key a link suggestion to `path` counts its choices under.
    static func linkKey(_ path: String) -> String { "link:" + path }

    /// The key a tag suggestion counts its choices under; `#Tag` and `#tag` are one tag.
    static func tagKey(_ tag: String) -> String { "tag:" + tag.lowercased() }

    static func ranked<Item>(_ items: [Item], by frecency: Frecency, at date: Date, key: (Item) -> String?,
                             keepsFirst: (Item) -> Bool = { _ in false }) -> [Item] {
        var kept: [Item] = []
        var scored: [(position: Int, score: Double, item: Item)] = []
        var rest: [Item] = []
        for (position, item) in items.enumerated() {
            if keepsFirst(item) { kept.append(item); continue }
            let itemScore = key(item).map { itemKey in frecency.score(of: itemKey, at: date) } ?? 0
            if itemScore >= threshold { scored.append((position, itemScore, item)) } else { rest.append(item) }
        }
        let sortedScored = scored.sorted { leftEntry, rightEntry in
            leftEntry.score != rightEntry.score ? leftEntry.score > rightEntry.score : leftEntry.position < rightEntry.position
        }
        return kept + sortedScored.map(\.item) + rest
    }
}

extension WorkspaceModel {
    /// `items` ranked by the open vault's suggestion scores (`SuggestionRanking`); as given without a vault.
    func rankedSuggestions<Item>(_ items: [Item], key: (Item) -> String?, keepsFirst: (Item) -> Bool = { _ in false }) -> [Item] {
        guard let vaultIdentifier = currentVaultIdentifier else { return items }
        let frecency = processServices.vaultUsageStore.frecency(.suggestions, forVault: vaultIdentifier)
        return SuggestionRanking.ranked(items, by: frecency, at: .now, key: key, keepsFirst: keepsFirst)
    }

    /// Counts a chosen link or tag suggestion in the open vault's scores.
    func recordSuggestionChoice(_ key: String) {
        guard let vaultIdentifier = currentVaultIdentifier else { return }
        processServices.vaultUsageStore.record(key, in: .suggestions, forVault: vaultIdentifier, at: .now)
    }
}
