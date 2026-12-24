/**
 * File: OpeningNoteStore.swift
 * ----------------------------
 * Layer: UI
 * Description: The opening note chosen for each vault on this device, shared by every window of the process.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The note a phone opens a vault on when no file was left open, for the vaults that have one chosen. The device's: another
/// device, and Obsidian, start where they were left.
@MainActor @Observable
final class OpeningNoteStore {
    /// Each vault's opening note as its path in the vault, under the vault's identifier, as the device keeps them.
    private var pathsByVault: [String: String]
    @ObservationIgnored private let defaults: UserDefaults

    static let defaultsKey = "GraphiteOpeningNotes"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        pathsByVault = defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }

    /// The vault's opening note, whether or not the file is still there; nil when none was chosen.
    func openingNote(forVault vaultIdentifier: UUID) -> VaultPath? {
        pathsByVault[vaultIdentifier.uuidString].flatMap { path in try? VaultPath(path) } // A path that no longer reads as one is no choice.
    }

    /// Chooses the vault's opening note; nil goes back to the note opened last.
    func setOpeningNote(_ path: VaultPath?, forVault vaultIdentifier: UUID) {
        guard pathsByVault[vaultIdentifier.uuidString] != path?.rawValue else { return }
        pathsByVault[vaultIdentifier.uuidString] = path?.rawValue
        defaults.set(pathsByVault, forKey: Self.defaultsKey)
    }

    /// Forgets a vault's opening note, as when the vault is removed.
    func forgetVault(_ vaultIdentifier: UUID) { setOpeningNote(nil, forVault: vaultIdentifier) }
}
