/**
 * File: LastVaultReading.swift
 * ----------------------------
 * Layer: UI
 * Description: Reads the vault used last while the first window is being made, so that the window's first frame can
 *              show its note instead of an empty column that is then drawn again and again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Synchronization
import GraphiteCore
import GraphiteApple

/// The vault used last, being read off the main actor from the moment Graphite starts.
///
/// SwiftUI takes a few hundred milliseconds to make the first window, and the vault was opened only after it had drawn
/// once: the window was then drawn again as the vault, its settings, its tabs and its file list arrived one by one.
/// The window shows what is read when it is made, or when it starts to open its vault, which waits for the reading no longer
/// than for the settings of any vault. When it has not ended by then, as when iCloud still downloads a settings file, or when
/// the vault cannot be read, the window opens the vault as it always did, and says what went wrong.
public final class LastVaultReading: Sendable {
    /// What a window needs to show the vault's tabs, in the vault's fonts.
    struct Vault: Sendable {
        let identifier: UUID
        let location: VaultLocation
        /// Open since before anything was read; the folder's security scope ends when nobody keeps this.
        let access: FolderAccess
        let settings: ObsidianSettings
        let appearance: ObsidianAppearance
    }

    /// The root's items in the vault's own order.
    struct RootListing: Sendable {
        let date: Date?
        let entries: [VaultEntry]
    }

    /// The reading for the window that shows its vault, and that window's tabs in it.
    struct InWindow {
        let reading: LastVaultReading
        let tabs: WindowTabsToRestore
    }

    private struct Progress {
        var vault: Vault?
        var rootListing: RootListing?
        /// The reading itself, nil once it is taken.
        var underWay: Task<Void, Never>?
        /// Whether a window took the vault, or opened its own without it: what is read after that is let go of.
        var isOver = false
    }

    private let progress = Mutex(Progress())
    let vaultIdentifier: UUID

    /// Starts reading the vault a launch reopens; nil for a launch that reopens none, or when none was opened yet.
    @MainActor
    public static func start(for launchMode: LaunchMode, processServices: ProcessServices) -> LastVaultReading? {
        guard launchMode.restoresLastVault, let vault = processServices.vaultLibrary.list.mostRecentlyOpened else { return nil }
        let reading = LastVaultReading(vaultIdentifier: vault.id)
        let updatesLinksWhenKeyIsAbsent = SettingsDevice.current == .phone
        reading.progress.withLock { progress in
            progress.underWay = Task.detached(priority: .userInitiated) { await reading.read(vault, updatesLinksWhenKeyIsAbsent: updatesLinksWhenKeyIsAbsent) }
        }
        return reading
    }

    init(vaultIdentifier: UUID) { self.vaultIdentifier = vaultIdentifier }

    /// Reads `vault`. Whatever fails here is left out: the window then opens the vault itself, and reports it.
    func read(_ vault: KnownVault, updatesLinksWhenKeyIsAbsent: Bool) async {
        guard let (access, refreshedLocation) = try? VaultLocator.access(vault.location) else { return } // See above.
        let store = VaultStore(root: access.root)
        guard (try? await store.checkFolderCanBeListed()) != nil else { return } // See above.
        async let settingsReading = store.settings(updatesLinksWhenKeyIsAbsent: updatesLinksWhenKeyIsAbsent)
        async let appearanceReading = store.appearance()
        guard let settings = try? await settingsReading, let appearance = try? await appearanceReading else { return } // See above.
        let readVault = Vault(identifier: vault.id, location: refreshedLocation ?? vault.location, access: access, settings: settings, appearance: appearance)
        let isOver = progress.withLock { progress in
            if !progress.isOver { progress.vault = readVault }
            return progress.isOver
        }
        if isOver { return }
        let date = await store.listingDate(of: .root)
        guard let entries = try? await store.children(of: .root, sortedBy: settings.fileSortOrder) else { return } // See above.
        progress.withLock { progress in
            if !progress.isOver { progress.rootListing = RootListing(date: date, entries: entries) }
        }
    }

    /// The reading, to wait for; nil once a window took the vault or opened its own.
    var underWay: Task<Void, Never>? { progress.withLock { progress in progress.underWay } }

    /// What is read by now, given to the first window that asks and to no other; nil when the vault is not read yet.
    func take() -> (vault: Vault, rootListing: RootListing?)? {
        progress.withLock { progress in
            guard let vault = progress.vault else { return nil }
            defer { progress = Progress(isOver: true) }
            return (vault, progress.rootListing)
        }
    }

    /// Lets go of what is read, and of what still will be: the window opens its vault itself.
    func leave() {
        progress.withLock { progress in progress = Progress(isOver: true) }
    }
}
