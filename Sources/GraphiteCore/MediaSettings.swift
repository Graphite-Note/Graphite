/**
 * File: MediaSettings.swift
 * -------------------------
 * Layer: Core
 * Description: The vault setting of 7 December 2026 in `.obsidian/graphite-media.json`, "Keep Videos in iCloud", read
 *              once on a device to carry it over to the device's own Offload Watched Videos (`VideoOffloadDelay`).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation

/// How a vault kept its videos, in `.obsidian/graphite-media.json`, which Obsidian ignores. Offloading became a setting of
/// each device on 2026-12-08 (`VideoOffloadDelay`): the file is only read, so a device that never chose a delay takes
/// When Its Note Closes from a vault that kept its videos in iCloud. It is never written again.
public struct MediaSettings: Equatable, Sendable {
    public static let configurationPath = ".obsidian/graphite-media.json"

    /// Videos stayed in iCloud until downloaded with Download: one played from iCloud was offloaded once its player was let
    /// go, which is the device's When Its Note Closes.
    public var keepsVideosInICloud: Bool

    public init(keepsVideosInICloud: Bool = false) {
        self.keepsVideosInICloud = keepsVideosInICloud
    }

    /// Reads the file; a missing file, a missing key or a value of another type takes the default.
    public init(configurationData: Data?) {
        let decoded = configurationData.flatMap { data in try? JSONDecoder().decode(JSONValue.self, from: data) } // Not JSON: the defaults.
        guard case .object(let fields) = decoded, case .bool(let keepsVideosInICloud) = fields["keepVideosInICloud"] else {
            self.init()
            return
        }
        self.init(keepsVideosInICloud: keepsVideosInICloud)
    }
}

extension VaultStore {
    /// How the vault kept its videos (`.obsidian/graphite-media.json`); defaults when the file is missing.
    public nonisolated func mediaSettings() async throws -> MediaSettings {
        try await readSettingsFile(at: MediaSettings.configurationPath, as: MediaSettings.init(configurationData:))
    }
}
