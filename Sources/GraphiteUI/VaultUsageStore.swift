/**
 * File: VaultUsageStore.swift
 * ---------------------------
 * Layer: UI
 * Description: What each vault's notes and commands were used for, and the searches it ran last, kept per vault on the
 *              device for every window of the process: the quick switcher and the command palette rank by it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// What a ranking is of.
enum FrecencyDomain: String, CaseIterable {
    /// Notes and files, by vault path.
    case files
    /// Palette commands, by command identifier.
    case commands
    /// Link and tag suggestions chosen while typing, by `SuggestionRanking.linkKey` and `tagKey`.
    case suggestions
    /// Folders Move to… moved items into, by vault path, listed first under its Recent.
    case moveDestinations

    /// How long a score takes to halve: a note is opened for days on end, a command is used less often.
    var halfLife: TimeInterval {
        switch self {
        case .files: Frecency.weekInSeconds
        case .commands: 2 * Frecency.weekInSeconds
        // Two days: a note or tag linked today is still near the top tomorrow, one linked a week ago has given its place back.
        case .suggestions: 2 * 24 * 3_600
        // Two weeks: notes are filed into the same few folders for a term, not every day.
        case .moveDestinations: 2 * Frecency.weekInSeconds
        }
    }
}

/// The frecency of each vault's files and commands and each vault's recent searches, remembered per vault on the device
/// the way `RecentFilesStore` remembers the recent files: one store for every window (`ProcessServices`), so two windows on
/// one vault share one ranking, and the device's preferences hold the same under the vault's key, written with each change.
@MainActor @Observable
final class VaultUsageStore {
    @ObservationIgnored private var frecencies: [String: Frecency] = [:]
    @ObservationIgnored private var recentSearchesByVault: [UUID: RecentSearches] = [:]
    /// Changes whenever a vault's recent searches change, so a view that read them is drawn again.
    private(set) var recentSearchesVersion = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func frecencyKey(_ domain: FrecencyDomain, forVault vaultIdentifier: UUID) -> String {
        "GraphiteFrecency." + domain.rawValue + "." + vaultIdentifier.uuidString
    }

    static func recentSearchesKey(forVault vaultIdentifier: UUID) -> String {
        "GraphiteRecentSearches." + vaultIdentifier.uuidString
    }

    // MARK: Frecency

    /// The vault's ranking of `domain`, read from the device the first time; empty for a vault never used.
    func frecency(_ domain: FrecencyDomain, forVault vaultIdentifier: UUID) -> Frecency {
        let key = Self.frecencyKey(domain, forVault: vaultIdentifier)
        if let loaded = frecencies[key] { return loaded }
        let stored = defaults.data(forKey: key).flatMap { data in try? JSONDecoder().decode(Frecency.self, from: data) } // Unreadable: start over.
        let loaded = stored ?? Frecency(halfLife: domain.halfLife)
        frecencies[key] = loaded
        return loaded
    }

    /// Counts one use of `item` in the vault's ranking of `domain`.
    func record(_ item: String, in domain: FrecencyDomain, forVault vaultIdentifier: UUID, at date: Date) {
        var ranking = frecency(domain, forVault: vaultIdentifier)
        ranking.record(item, at: date)
        store(ranking, domain, forVault: vaultIdentifier)
    }

    /// Moves the use of a renamed or moved file or folder to its new path: as a file opened, a folder moved into and a link suggested.
    func renameFile(_ oldPath: String, to newPath: String, forVault vaultIdentifier: UUID) {
        updatePathRankings(forVault: vaultIdentifier) { ranking, key in ranking.rename(key(oldPath), to: key(newPath)) }
    }

    func removeFile(_ path: String, forVault vaultIdentifier: UUID) {
        updatePathRankings(forVault: vaultIdentifier) { ranking, key in ranking.remove(key(path)) }
    }

    /// Changes each ranking that names files or folders, given with the key it keeps a path under.
    private func updatePathRankings(forVault vaultIdentifier: UUID, change: (_ ranking: inout Frecency, _ key: (String) -> String) -> Void) {
        for domain in FrecencyDomain.allCases {
            let key: (String) -> String
            switch domain {
            case .files, .moveDestinations: key = { path in path }
            case .suggestions: key = SuggestionRanking.linkKey
            case .commands: continue
            }
            var ranking = frecency(domain, forVault: vaultIdentifier)
            change(&ranking, key)
            store(ranking, domain, forVault: vaultIdentifier)
        }
    }

    private func store(_ ranking: Frecency, _ domain: FrecencyDomain, forVault vaultIdentifier: UUID) {
        let key = Self.frecencyKey(domain, forVault: vaultIdentifier)
        guard ranking != frecencies[key] else { return }
        frecencies[key] = ranking
        if let data = try? JSONEncoder().encode(ranking) { defaults.set(data, forKey: key) } // An unencodable ranking stays in memory only.
    }

    // MARK: Recent searches

    /// The vault's recent searches, read from the device the first time.
    func recentSearches(forVault vaultIdentifier: UUID) -> RecentSearches {
        _ = recentSearchesVersion // Read so that a view using the searches follows their changes.
        if let loaded = recentSearchesByVault[vaultIdentifier] { return loaded }
        let loaded = RecentSearches(queries: defaults.stringArray(forKey: Self.recentSearchesKey(forVault: vaultIdentifier)) ?? [])
        recentSearchesByVault[vaultIdentifier] = loaded
        return loaded
    }

    func updateRecentSearches(_ recentSearches: RecentSearches, forVault vaultIdentifier: UUID) {
        guard recentSearches != self.recentSearches(forVault: vaultIdentifier) else { return }
        recentSearchesByVault[vaultIdentifier] = recentSearches
        recentSearchesVersion += 1
        defaults.set(recentSearches.queries, forKey: Self.recentSearchesKey(forVault: vaultIdentifier))
    }

    /// Forgets everything kept for a vault, in memory and on the device, as when the vault is removed.
    func forgetVault(_ vaultIdentifier: UUID) {
        for domain in FrecencyDomain.allCases {
            let key = Self.frecencyKey(domain, forVault: vaultIdentifier)
            frecencies[key] = nil
            defaults.removeObject(forKey: key)
        }
        recentSearchesByVault[vaultIdentifier] = nil
        recentSearchesVersion += 1
        defaults.removeObject(forKey: Self.recentSearchesKey(forVault: vaultIdentifier))
    }
}
