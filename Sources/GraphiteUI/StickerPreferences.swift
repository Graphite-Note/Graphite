/**
 * File: StickerPreferences.swift
 * ------------------------------
 * Layer: UI
 * Description: What this device keeps about stickers: the vault folder they are in, and the names of the last ones
 *              used.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The stickers folder named in Settings › Files and Links, and the order the stickers are offered in. Both are kept on
/// the device; the stickers themselves are ordinary files of the vault.
@MainActor @Observable
final class StickerPreferences {
    private enum Key {
        static let folder = "GraphiteStickerFolder"
        static let lastUsedNames = "GraphiteLastUsedStickers"
    }

    /// How the vault folder itself is stored, as Obsidian stores it for attachments: an empty text is no choice.
    private static let storedVaultFolder = "/"

    private let defaults: UserDefaults

    /// The vault folder the stickers are in.
    private(set) var folder: VaultPath
    /// The file names of the stickers last used, the last one first; a name whose file is gone is passed over.
    private(set) var lastUsedNames: [String]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        folder = defaults.string(forKey: Key.folder).flatMap(Self.folder(fromStoredText:)) ?? StickerListing.defaultFolder
        lastUsedNames = defaults.stringArray(forKey: Key.lastUsedNames) ?? []
    }

    /// The folder's path as the settings show it, "/" for the vault folder itself.
    var shownFolder: String { folder == .root ? Self.storedVaultFolder : folder.rawValue }

    /// Takes the folder typed in Settings; a blank text goes back to Stickers. Says whether the text names a folder
    /// that can be in the vault, and keeps the folder there was when it does not.
    func chooseFolder(typed typedText: String) -> Bool {
        guard !typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            choose(StickerListing.defaultFolder)
            return true
        }
        guard let typedFolder = Self.folder(fromStoredText: typedText) else { return false }
        choose(typedFolder)
        return true
    }

    /// Takes a folder of the vault, the vault folder itself included.
    func choose(_ chosenFolder: VaultPath) {
        guard chosenFolder != folder else { return }
        folder = chosenFolder
        defaults.set(shownFolder, forKey: Key.folder)
    }

    func wasUsed(_ sticker: VaultPath) {
        lastUsedNames = StickerListing.rememberedNames(lastUsedNames, afterUsing: sticker.name)
        defaults.set(lastUsedNames, forKey: Key.lastUsedNames)
    }

    private static func folder(fromStoredText text: String) -> VaultPath? {
        guard !text.isEmpty, let folder = SettingsFolderPath.normalizedFolder(fromTypedText: text) else { return nil }
        return try? VaultPath(folder) // Normalized above, so it is a path; otherwise no folder is named.
    }
}
