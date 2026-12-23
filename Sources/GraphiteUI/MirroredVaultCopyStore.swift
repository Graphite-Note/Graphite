/**
 * File: MirroredVaultCopyStore.swift
 * ----------------------------------
 * Layer: UI
 * Description: Each vault's last copy to PostgreSQL, kept on the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphitePostgreSQLMirror

/// Each vault's last copy to PostgreSQL from this device, kept under the vault's key in the device's preferences, so that a
/// vault whose folder was renamed takes its old rows away with its next copy.
@MainActor
struct MirroredVaultCopyStore {
    let defaults: UserDefaults

    static func defaultsKey(forVault vaultIdentifier: UUID) -> String {
        "GraphiteMirroredVaultCopy." + vaultIdentifier.uuidString
    }

    func setLastCopy(_ copy: MirroredVaultCopy, ofVault vaultIdentifier: UUID) {
        guard let encodedCopy = try? JSONEncoder().encode(copy) else { return } // Not encodable: old rows would stay, as without it.
        defaults.set(encodedCopy, forKey: Self.defaultsKey(forVault: vaultIdentifier))
    }

    /// The last copy of the vault `source` is made from. Nil when none is known, and when another vault of this device's
    /// list has the name it went under: those rows are that vault's now, or will be.
    func lastCopy(for source: PostgreSQLMirrorSource) -> MirroredVaultCopy? {
        guard let vaultIdentifier = source.vaultIdentifier, let encodedCopy = defaults.data(forKey: Self.defaultsKey(forVault: vaultIdentifier)),
              let copy = try? JSONDecoder().decode(MirroredVaultCopy.self, from: encodedCopy), // Unreadable: nothing is known.
              !source.otherVaultNames.contains(copy.vaultName) else { return nil }
        return copy
    }
}
