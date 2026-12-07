/**
 * File: MediaSettings.swift
 * -------------------------
 * Layer: Core
 * Description: How a vault keeps its videos, in `.obsidian/graphite-media.json`: whether videos stay in iCloud until
 *              downloaded by hand, so that a device downloads no video the person did not ask for.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import Foundation

/// How a vault keeps its videos, in `.obsidian/graphite-media.json`, which Obsidian ignores. A setting of the vault, so
/// every device of the vault follows it; which videos each device downloaded by hand is the device's own.
/// Keys this build does not know are kept when the file is written.
public struct MediaSettings: Equatable, Sendable {
    public static let configurationPath = ".obsidian/graphite-media.json"

    /// Videos stay in iCloud until downloaded with Download: one played from iCloud is given back once its player is let
    /// go, and downloads iCloud made by itself are given back when the vault opens.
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

    /// The file with these settings, keeping any other keys it has; throws for a file that is not a JSON object, which
    /// is then left as it is.
    public func mergedConfigurationData(existingData: Data?) throws -> Data {
        try PluginConfiguration.merged(existingData: existingData, values: ["keepVideosInICloud": keepsVideosInICloud])
    }
}

extension VaultStore {
    /// How the vault keeps its videos (`.obsidian/graphite-media.json`); defaults when the file is missing.
    public func mediaSettings() throws -> MediaSettings {
        try MediaSettings(configurationData: configurationData(at: MediaSettings.configurationPath))
    }

    public func saveMediaSettings(_ settings: MediaSettings) throws {
        try saveConfiguration(at: MediaSettings.configurationPath) { existingData in try settings.mergedConfigurationData(existingData: existingData) }
    }
}
