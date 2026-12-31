/**
 * File: FormerPostgreSQLMirror.swift
 * ----------------------------------
 * Layer: UI
 * Description: What is left on a device of the PostgreSQL Mirror, a core plugin until it became a program of its own, and
 *              what Settings says of it there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation

/// The PostgreSQL Mirror, which left Graphite on 2026-12-31 for a separate Mac program. What a device stored for it stays
/// as it was: the plugin's name among those turned on, the server without its password, each vault's last copy, and the
/// password in the keychain (service "Graphite PostgreSQL Mirror"). Nothing but Settings › Core Plugins reads any of it.
enum FormerPostgreSQLMirror {
    /// The core plugin's raw value, which a device that turned it on lists under `CorePluginSwitches.turnedOnKey`.
    static let pluginName = "postgreSQLMirror"
    /// The server's settings as JSON.
    static let configurationKey = "GraphitePostgreSQLMirrorConfiguration"

    static let title = "PostgreSQL Mirror"
    static let systemImage = "cylinder.split.1x2"
    static let linkTitle = "Open the Download Page"
    static var explanation: String {
        #if os(macOS)
        "This is a separate program now. Graphite no longer copies your notes into PostgreSQL."
        #else
        "This is a separate program now, which runs on a Mac. Graphite no longer copies your notes into PostgreSQL."
        #endif
    }

    /// The vault's last copy, removed with the vault.
    static func lastCopyKey(forVault vaultIdentifier: UUID) -> String {
        "GraphiteMirroredVaultCopy." + vaultIdentifier.uuidString
    }

    static func wasUsed(accordingTo defaults: UserDefaults) -> Bool {
        wasTurnedOn(accordingTo: defaults) || wasSetUp(accordingTo: defaults)
    }

    static func wasTurnedOn(accordingTo defaults: UserDefaults) -> Bool {
        defaults.stringArray(forKey: CorePluginSwitches.turnedOnKey)?.contains(pluginName) == true
    }

    /// Whether a server's address was given. Settings that cannot be read name none.
    private static func wasSetUp(accordingTo defaults: UserDefaults) -> Bool {
        struct StoredConfiguration: Decodable { let host: String }
        guard let data = defaults.data(forKey: configurationKey),
              let configuration = try? JSONDecoder().decode(StoredConfiguration.self, from: data) else { return false } // Unreadable: no server was set up.
        return !configuration.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
