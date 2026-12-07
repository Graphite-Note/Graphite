/**
 * File: WorkspaceVideoDownloads.swift
 * -----------------------------------
 * Layer: UI
 * Description: The open vault's "Keep Videos in iCloud" setting (`.obsidian/graphite-media.json`): read with the vault's
 *              other settings, saved from Settings › Files and Links › Videos, and the pass made when the vault opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Reads how the vault keeps its videos; a file that cannot be read keeps them as Graphite does by default.
    func reloadMediaSettings(from store: VaultStore) async {
        let settings = (try? await store.mediaSettings()) ?? MediaSettings() // Unreadable: the default, and the file is left as it is.
        guard store === self.store else { return }
        videoDownloads.useVault(root: folderAccess?.root, identifier: currentVaultIdentifier, settings: settings, defaults: deviceDefaults)
    }

    /// Saves the vault's "Keep Videos in iCloud"; turned on, the videos iCloud downloaded by itself are given back at once.
    func setKeepsVideosInICloud(_ keepsVideosInICloud: Bool) async {
        guard let store else { return }
        let settings = MediaSettings(keepsVideosInICloud: keepsVideosInICloud)
        do {
            try await store.saveMediaSettings(settings)
            videoDownloads.settingsSaved(settings)
            if keepsVideosInICloud { giveBackVideoDownloadsNotKept() }
        } catch {
            errorMessage.report(error)
        }
    }

    /// While the vault keeps its videos in iCloud, gives back the downloads of videos not downloaded by hand, after the
    /// vault's documents are showing.
    func giveBackVideoDownloadsNotKept() {
        guard videoDownloads.keepsVideosInICloud else { return }
        let videoDownloads = videoDownloads
        Task(priority: .utility) { await videoDownloads.giveBackDownloadsNotKept() }
    }
}
