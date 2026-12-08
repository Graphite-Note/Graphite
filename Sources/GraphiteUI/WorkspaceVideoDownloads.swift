/**
 * File: WorkspaceVideoDownloads.swift
 * -----------------------------------
 * Layer: UI
 * Description: The open vault's videos on this device: the vault given to `VideoDownloads` when it opens (with the
 *              vault setting of 7 December 2026 carried over to the device once), and the passes that offload the videos
 *              the device's delay makes due, when the vault opens, when the app comes to the front and every 15 minutes.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 08/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Gives the vault to the window's videos. A vault file that cannot be read carries nothing over.
    func reloadMediaSettings(from store: VaultStore) async {
        let vaultSettings = (try? await store.mediaSettings()) ?? MediaSettings() // Unreadable: nothing carried over, and the file is left as it is.
        guard store === self.store else { return }
        videoDownloads.useVault(root: folderAccess?.root, identifier: currentVaultIdentifier, vaultSettings: vaultSettings, defaults: deviceDefaults)
    }

    /// How often the delay's pass runs while the app is in front.
    static let videoOffloadPassInterval: Duration = .seconds(15 * 60)

    /// Offloads the videos the device's delay makes due, after the vault's documents are showing, then again every 15
    /// minutes until the app leaves the front (`stopVideoOffloadPasses`). A vault kept only on this device has no pass:
    /// nothing in it can be offloaded, and its window's clock keeps no 15-minute wait.
    func startVideoOffloadPasses() {
        videoOffloadPasses?.cancel()
        videoOffloadPasses = nil
        guard videoDownloads.vaultIsInCloud else { return }
        let videoDownloads = videoDownloads
        let clock = clock
        videoOffloadPasses = Task(priority: .utility) {
            while !Task.isCancelled {
                await videoDownloads.offloadDueVideos()
                try? await clock.sleep(for: Self.videoOffloadPassInterval) // Cancelled: the loop ends.
            }
        }
    }

    func stopVideoOffloadPasses() {
        videoOffloadPasses?.cancel()
        videoOffloadPasses = nil
    }
}
