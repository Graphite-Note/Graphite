/**
 * File: CommunityPluginHostVaultChanges.swift
 * -------------------------------------------
 * Layer: UI
 * Description: Which of the changes reported in the vault's folder community plugins are told of, by their paths in
 *              the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

extension CommunityPluginHost {
    /// The vault paths of the locations, in order. Obsidian tells plugins nothing of hidden files; of those, only the
    /// ones of the configuration folder matter, which hold the plugins' own settings.
    nonisolated static func pathsPluginsHearOf(_ changedLocations: Set<URL>, root: URL) -> [String] {
        let rootPrefix = WorkspaceModel.comparablePath(of: root) + "/"
        return changedLocations.compactMap { location -> String? in
            let locationPath = WorkspaceModel.comparablePath(of: location)
            guard locationPath.hasPrefix(rootPrefix) else { return nil }
            let path = String(locationPath.dropFirst(rootPrefix.count))
            let isHidden = path.hasPrefix(".") || path.contains("/.")
            return isHidden && !path.hasPrefix(".obsidian/") ? nil : path
        }.sorted()
    }
}
