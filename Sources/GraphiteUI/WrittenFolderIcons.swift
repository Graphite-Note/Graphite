/**
 * File: WrittenFolderIcons.swift
 * ------------------------------
 * Layer: UI
 * Description: The pictures one vault's folders last had as their icons in the Finder, kept on the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// The pictures of Graphite's that one vault's folders last had as Finder's custom icons, kept under the vault's key in the
/// device's preferences as `RecentFilesStore` keeps the recent files. Only the Mac writes such icons, so only it keeps any.
///
/// A folder renamed or moved is listed anew, and what is kept of it is noted again from what Finder shows.
@MainActor
final class WrittenFolderIcons {
    private var iconsByFolder: [String: WrittenFolderIcon] = [:]
    /// Nil keeps them for this run only.
    private var storage: (defaults: UserDefaults, key: String)?

    nonisolated init() {}

    init(defaults: UserDefaults, vaultIdentifier: UUID) {
        let key = Self.defaultsKey(forVault: vaultIdentifier)
        storage = (defaults, key)
        guard let storedIcons = defaults.data(forKey: key) else { return }
        iconsByFolder = (try? JSONDecoder().decode([String: WrittenFolderIcon].self, from: storedIcons)) ?? [:] // Unreadable: nothing is known.
    }

    static func defaultsKey(forVault vaultIdentifier: UUID) -> String {
        "GraphiteWrittenFolderIcons." + vaultIdentifier.uuidString
    }

    var isEmpty: Bool { iconsByFolder.isEmpty }

    func icon(of folder: VaultPath) -> WrittenFolderIcon? { iconsByFolder[folder.rawValue] }

    /// Remembers a folder's icon; nil forgets it.
    func setIcon(_ icon: WrittenFolderIcon?, of folder: VaultPath) {
        guard iconsByFolder[folder.rawValue] != icon else { return }
        iconsByFolder[folder.rawValue] = icon
        guard let storage else { return }
        if iconsByFolder.isEmpty {
            storage.defaults.removeObject(forKey: storage.key)
        } else if let encodedIcons = try? JSONEncoder().encode(iconsByFolder) { // Not encodable: kept for this run only.
            storage.defaults.set(encodedIcons, forKey: storage.key)
        }
    }
}
