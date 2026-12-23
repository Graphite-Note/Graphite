/**
 * File: PropertyChoiceBook.swift
 * ------------------------------
 * Layer: UI
 * Description: The open vault's Select and Status choices as the Properties panel shows them, read from and written to
 *              `.obsidian/graphite-property-choices.json` (`PropertyChoiceList`), and what the panel is handed to use them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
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
    /// The file could not be read, as one iCloud has not downloaded: the list shown is empty, not the file's.
    @ObservationIgnored private var isUnread = false

    /// Reads the file again; a file Graphite cannot read leaves no choices, and is never written over.
    func reload(from store: VaultStore?) async {
        guard let store else { return }
        let readList = try? await store.propertyChoices() // Unreadable: no choices, file left alone.
        isUnread = readList == nil
        readStore = ObjectIdentifier(store)
        let read = readList ?? PropertyChoiceList()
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

    /// Changes the property's choices as the file has them now, and nothing for a property that is plain text by now: a
    /// colour panel left open hands back a colour long after its row was drawn, and the choices may have changed since.
    func change(choicesForKey key: String, in store: VaultStore, by change: @escaping @Sendable (PropertyChoiceSet) -> PropertyChoiceSet) async throws {
        list = try await store.updatePropertyChoices { written in
            guard let choices = written.choices(forKey: key) else { return }
            written.setChoices(change(choices), forKey: key)
        }
        readStore = ObjectIdentifier(store)
    }

    /// Writes the property's choices, or none, into the file, keeping what another build or device wrote meanwhile.
    /// A set made while the file had not been read holds none of the choices the property has there: it is not written
    /// over them, and the file's show instead.
    func save(_ set: PropertyChoiceSet?, forKey key: String, in store: VaultStore) async throws {
        if isUnread || readStore != ObjectIdentifier(store) {
            let written = try await store.propertyChoices()
            list = written
            readStore = ObjectIdentifier(store)
            isUnread = false
            guard written.choices(forKey: key) == nil else {
                throw PropertyChoicesReadLate(key: key)
            }
        }
        list = try await store.updatePropertyChoices { written in written.setChoices(set, forKey: key) }
        readStore = ObjectIdentifier(store)
    }
}

/// A change of a property's choices refused because the file's own could only be read as it was to be saved.
private struct PropertyChoicesReadLate: LocalizedError {
    let key: String

    var errorDescription: String? { "The choices of “\(key)” could only be read now, so your change was not saved. Make it again." }
}

/// What the Properties panel uses of the vault's choices: no workspace, only the property's choices and their saving.
@MainActor
struct PropertyChoiceAccess {
    /// The property's choices; nil while it is plain text.
    let choices: (String) -> PropertyChoiceSet?
    /// Gives the property these choices, or none.
    let save: (String, PropertyChoiceSet?) async -> Void
    /// Changes the property's choices as they are when it is called.
    var change: (_ key: String, _ change: @escaping @Sendable (PropertyChoiceSet) -> PropertyChoiceSet) async -> Void = { _, _ in }
    /// Gives a property renamed in one note the choices of its old name, which the vault's other notes still use.
    let copy: (_ oldName: String, _ newName: String) async -> Void
    /// Reads the file again.
    let reload: () async -> Void
}
