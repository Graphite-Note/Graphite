/**
 * File: PropertyChoiceBook.swift
 * ------------------------------
 * Layer: UI
 * Description: The open vault's Select and Status choices as the Properties panel shows them, read from and written to
 *              `.obsidian/graphite-property-choices.json` (`PropertyChoiceList`), and what the panel is handed to use them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The choices of the open vault, kept by the workspace. Panels read them while they are drawn and reload them when
/// they appear, so choices made on another device show once the file has synced.
@MainActor @Observable
final class PropertyChoiceBook {
    private(set) var list = PropertyChoiceList()
    /// The vault the list was read from: another vault's choices never show.
    @ObservationIgnored private var readStore: ObjectIdentifier?

    /// Reads the file again; a file Graphite cannot read leaves no choices, and is never written over.
    func reload(from store: VaultStore?) async {
        guard let store else { return }
        let read = (try? await store.propertyChoices()) ?? PropertyChoiceList() // Unreadable: no choices, file left alone.
        readStore = ObjectIdentifier(store)
        if read != list { list = read }
    }

    func choices(forKey key: String, in store: VaultStore?) -> PropertyChoiceSet? {
        guard let store, readStore == ObjectIdentifier(store) else { return nil }
        return list.choices(forKey: key)
    }

    /// Gives `newKey` the choices of `oldKey`, keeping the old name's (`PropertyChoiceList.copyChoices`), in one write.
    func copyChoices(from oldKey: String, to newKey: String, in store: VaultStore) async throws {
        list = try await store.updatePropertyChoices { written in written.copyChoices(from: oldKey, to: newKey) }
        readStore = ObjectIdentifier(store)
    }

    /// Writes the property's choices, or none, into the file, keeping what another build or device wrote meanwhile.
    func save(_ set: PropertyChoiceSet?, forKey key: String, in store: VaultStore) async throws {
        list = try await store.updatePropertyChoices { written in written.setChoices(set, forKey: key) }
        readStore = ObjectIdentifier(store)
    }
}

/// What the Properties panel uses of the vault's choices: no workspace, only the property's choices and their saving.
@MainActor
struct PropertyChoiceAccess {
    /// The property's choices; nil while it is plain text.
    let choices: (String) -> PropertyChoiceSet?
    /// Gives the property these choices, or none.
    let save: (String, PropertyChoiceSet?) async -> Void
    /// Gives a property renamed in one note the choices of its old name, which the vault's other notes still use.
    let copy: (_ oldName: String, _ newName: String) async -> Void
    /// Reads the file again.
    let reload: () async -> Void
}
