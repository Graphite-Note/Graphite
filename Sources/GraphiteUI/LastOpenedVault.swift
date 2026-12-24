/**
 * File: LastOpenedVault.swift
 * ---------------------------
 * Layer: UI
 * Description: The vault Graphite had open last and access to its folder, for shortcuts that run without a window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// The vault a shortcut that runs without Graphite's windows works in.
enum LastOpenedVault {
    /// The vault's folder cannot be reached (Graphite's iCloud Drive folder without iCloud, a folder moved or deleted), with
    /// the reason in words a shortcut can show.
    struct Unreachable: Error, Equatable {
        let reason: String
    }

    /// The vault opened most recently of the list the windows saved (`VaultLibrary`, which passes over an entry this build
    /// cannot decode), or nil when none was saved.
    @MainActor
    static func vault(in defaults: UserDefaults) -> KnownVault? {
        VaultLibrary(defaults: defaults).vaults.max { first, second in first.lastOpenedDate < second.lastOpenedDate }
    }

    /// Access to the vault's folder. A folder that cannot be reached says why, in the folder access's own words where it
    /// has them (iCloud Drive off or signed out, a folder of Graphite's moved or deleted), else by the vault's name (a
    /// picked folder whose bookmark no longer resolves): "Open the vault in Graphite once" would not mend an iCloud Drive
    /// vault without an iCloud account.
    static func accessFolder(of vault: KnownVault) async throws -> FolderAccess {
        do {
            return try await VaultLocator.accessInBackground(vault.location).access
        } catch let unreachable as GraphiteError {
            throw Unreachable(reason: unreachable.errorDescription ?? movedReason(of: vault))
        } catch {
            throw Unreachable(reason: movedReason(of: vault))
        }
    }

    private static func movedReason(of vault: KnownVault) -> String {
        "Graphite can't find the vault “\(vault.name)”. It may have been moved, renamed or deleted. Open it in Graphite, then try again."
    }
}
