/**
 * File: WorkspaceExternalChanges.swift
 * ------------------------------------
 * Layer: UI
 * Description: What the workspace does with files another app changed: settings, snippets, plugins and themes are read
 *              again, and the changed notes and folders refreshed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Takes in a batch of changes other apps made, once their reports settled (`ExternalChangeQueue`).
    func takeInExternalChanges(_ changedLocations: Set<URL>) async {
        guard let root = folderAccess?.root, let refreshedStore = store else { return }
        let (refresh, styleChanges) = await Self.sortExternalChanges(changedLocations, root: root)
        // Another vault may have opened meanwhile; these paths name files of the old one.
        guard store === refreshedStore else { return }
        await takeInChangedVaultConfiguration(styleChanges, among: changedLocations)
        await applyExternalChanges(refresh)
        if styleChanges.changesFolderLooks { listings.haveEveryFolderListItself() }
    }

    /// Tells the changed notes and folders from the vault's settings, themes and snippets.
    /// Resolving thousands of reported paths takes a noticeable time, and so does looking
    /// at each for a style file (about 2 s of a sync's reports in a vault of 30,000 notes),
    /// so both are kept off the main thread.
    private static func sortExternalChanges(_ changedLocations: Set<URL>, root: URL) async -> (ExternalChangeRefresh, ExternalStyleChanges) {
        let maximumFileCount = maximumIncrementalRefreshCount
        return await Task.detached(priority: .utility) {
            (ExternalChangeRefresh(changedLocations: changedLocations, root: root, maximumFileCount: maximumFileCount),
             ExternalStyleChanges(changedLocations: changedLocations))
        }.value
    }

    /// Reads again what changed of the vault's settings, math snippets, plugins, themes and style snippets.
    private func takeInChangedVaultConfiguration(_ styleChanges: ExternalStyleChanges, among changedLocations: Set<URL>) async {
        // Obsidian, another device or another window changed a setting. The next one written here goes over that file.
        // Not waited for: a settings file iCloud has still to download would hold back the notes that changed with it.
        if styleChanges.changesSettings { _ = startReadingVaultSettings() }
        readMathSnippetsIfChanged()
        await communityPlugins.pluginFilesMayHaveChanged(changedLocations)
        // A theme or snippet file was added, changed or removed; theme settings list these hidden folders.
        if styleChanges.changesThemesOrSnippets {
            communityPlugins.vaultStylesDidChange()
            appearance.theme.scheduleRefresh()
            styleFilesVersion += 1
        }
    }
}
