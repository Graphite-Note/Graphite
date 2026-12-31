/**
 * File: IndexOpeningAhead.swift
 * -----------------------------
 * Layer: UI
 * Description: The index of the vault a launch comes back to, asked for while the window is still being drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation

/// Opens the index of the vault read at a start, so that the window shows the vault with it: a note shown before its index said
/// "Still reading the vault…" in the place of a picture, and its text moved down when the picture was found (seen 2026-12-30).
/// Whoever begins this takes the index once, or leaves it, which ends its lease.
@MainActor
final class IndexOpeningAhead {
    private var opened: OpenedIndex?
    private var isLeft = false
    /// The vault as the window took it from the reading, when that was before the reading had ended.
    private var shownVault: LastVaultReading.Vault?
    /// Ends once the index is there or cannot be had.
    private(set) var underWay = Task<Void, Never> {}

    /// - Parameter open: Opens the vault's index, or answers nil when the folder is not that vault's any more or the index cannot be
    ///   opened; it is then asked for again behind the documents, which tells the person.
    init(for reading: LastVaultReading, open: @escaping @MainActor (LastVaultReading.Vault) async -> OpenedIndex?) {
        underWay = Task { [weak self] in
            await reading.underWay?.value
            guard self?.isLeft == false, let vault = reading.vault ?? self?.shownVault, let openedIndex = await open(vault) else { return }
            guard let self, !isLeft else { return openedIndex.lease.end() }
            opened = openedIndex
        }
    }

    /// The index when it is there as the window shows `vault`. It is given once; its lease is the caller's to end.
    func take(toShow vault: LastVaultReading.Vault) -> OpenedIndex? {
        shownVault = vault
        return take()
    }

    private func take() -> OpenedIndex? {
        defer { opened = nil }
        return opened
    }

    /// The index once it is there; nil when it cannot be had, or was taken or left.
    func takeOnceOpened() async -> OpenedIndex? {
        await underWay.value
        return take()
    }

    /// The vault does not show in this window after all.
    func leave() {
        isLeft = true
        take()?.lease.end()
    }
}
