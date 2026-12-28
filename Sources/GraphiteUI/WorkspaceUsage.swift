/**
 * File: WorkspaceUsage.swift
 * --------------------------
 * Layer: UI
 * Description: What the open vault's notes and commands were used for, and the searches it ran last: read to rank the quick
 *              switcher and the command palette and to list recent searches, written as notes open, commands run and
 *              searches are chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 28/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// How the open vault's files were used, as the quick switcher ranks them; empty without a vault.
    var fileFrecency: Frecency {
        currentVaultIdentifier.map { vaultIdentifier in processServices.vaultUsageStore.frecency(.files, forVault: vaultIdentifier) }
            ?? Frecency(halfLife: FrecencyDomain.files.halfLife)
    }

    /// How the open vault's palette commands were used.
    var commandFrecency: Frecency {
        currentVaultIdentifier.map { vaultIdentifier in processServices.vaultUsageStore.frecency(.commands, forVault: vaultIdentifier) }
            ?? Frecency(halfLife: FrecencyDomain.commands.halfLife)
    }

    /// Counts a file opened in a tab.
    func recordFileUse(_ path: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.vaultUsageStore.record(path.rawValue, in: .files, forVault: currentVaultIdentifier, at: .now)
    }

    /// What Graphite keeps of a file that shows in its tab, and whether iCloud has other versions of it.
    func noteFileShown(_ path: VaultPath) {
        recentFiles.record(path)
        recordFileUse(path)
        if let currentVaultIdentifier { vaultLibrary.setLastOpenedDocument(path, inVault: currentVaultIdentifier) }
        checkConflictVersions(of: [path])
    }

    /// The folders of `folders` that Move to… moved items into, most used lately as of `now` first; a folder never moved into
    /// is left out.
    func rankedMoveDestinations(among folders: [VaultPath], at now: Date) -> [VaultPath] {
        guard let currentVaultIdentifier else { return [] }
        let ranking = processServices.vaultUsageStore.frecency(.moveDestinations, forVault: currentVaultIdentifier)
        let usedFolders = Dictionary(folders.lazy.filter { folder in ranking.score(of: folder.rawValue, at: now) > 0 }
                                         .map { folder in (folder.rawValue, folder) },
                                     uniquingKeysWith: { firstFolder, _ in firstFolder })
        return ranking.ordered(Array(usedFolders.keys), at: now).compactMap { key in usedFolders[key] }
    }

    /// Counts a folder Move to… moved items into.
    func recordMoveDestination(_ folder: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.vaultUsageStore.record(folder.rawValue, in: .moveDestinations, forVault: currentVaultIdentifier, at: .now)
    }

    /// Counts a palette command run.
    func recordCommandUse(_ commandIdentifier: String) {
        guard let currentVaultIdentifier else { return }
        processServices.vaultUsageStore.record(commandIdentifier, in: .commands, forVault: currentVaultIdentifier, at: .now)
    }

    /// Keeps the use of a moved file or folder with it.
    func followMoveInUsage(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.vaultUsageStore.renameFile(oldPath.rawValue, to: newPath.rawValue, forVault: currentVaultIdentifier)
    }

    /// Forgets the use of a deleted file or folder.
    func forgetInUsage(_ removedPath: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.vaultUsageStore.removeFile(removedPath.rawValue, forVault: currentVaultIdentifier)
    }

    /// The open vault's recent searches.
    var recentSearches: RecentSearches {
        get { currentVaultIdentifier.map { vaultIdentifier in processServices.vaultUsageStore.recentSearches(forVault: vaultIdentifier) } ?? RecentSearches() }
        set {
            guard let currentVaultIdentifier else { return }
            processServices.vaultUsageStore.updateRecentSearches(newValue, forVault: currentVaultIdentifier)
        }
    }

    /// Remembers a search the person chose to run (by submitting it or opening one of its results).
    func recordSearch(_ query: String) {
        var searches = recentSearches
        searches.record(query)
        recentSearches = searches
    }
}
