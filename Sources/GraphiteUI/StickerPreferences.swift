/**
 * File: StickerPreferences.swift
 * ------------------------------
 * Layer: UI
 * Description: What this device keeps about stickers: the vault folder they are in, and the names of the last ones
 *              used.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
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
        static let foldersAfterMoves = "GraphiteStickerFoldersAfterMoves"
    }

    /// How the vault folder itself is stored, as Obsidian stores it for attachments: an empty text is no choice.
    private static let storedVaultFolder = "/"

    private let defaults: UserDefaults

    /// The folder chosen in Settings, in every vault but those whose own was moved (`folder(inVault:)`).
    private(set) var folder: VaultPath
    /// Where that folder went in the vaults it was renamed or moved in, by the vault's identifier. The other vaults can have a
    /// folder of the old name, which stays theirs.
    private var foldersAfterMoves: [String: String]
    /// The file names of the stickers last used, the last one first; a name whose file is gone is passed over.
    private(set) var lastUsedNames: [String]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        folder = defaults.string(forKey: Key.folder).flatMap(Self.folder(fromStoredText:)) ?? StickerListing.defaultFolder
        lastUsedNames = defaults.stringArray(forKey: Key.lastUsedNames) ?? []
        foldersAfterMoves = defaults.dictionary(forKey: Key.foldersAfterMoves) as? [String: String] ?? [:]
    }

    /// The folder the stickers of a vault are in.
    func folder(inVault vaultIdentifier: UUID?) -> VaultPath {
        vaultIdentifier.flatMap { identifier in foldersAfterMoves[identifier.uuidString] }.flatMap(Self.folder(fromStoredText:)) ?? folder
    }

    /// The folder's path as the settings show it, "/" for the vault folder itself.
    func shownFolder(inVault vaultIdentifier: UUID?) -> String { Self.shownText(of: folder(inVault: vaultIdentifier)) }

    private static func shownText(of folder: VaultPath) -> String { folder == .root ? storedVaultFolder : folder.rawValue }

    /// Takes the folder typed in Settings; a blank text goes back to Stickers. Says whether the text names a folder
    /// that can be in the vault, and keeps the folder there was when it does not.
    /// - Parameter vaultIdentifier: The vault whose folder the settings show.
    func chooseFolder(typed typedText: String, inVault vaultIdentifier: UUID? = nil) -> Bool {
        guard !typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            choose(StickerListing.defaultFolder, inVault: vaultIdentifier)
            return true
        }
        guard let typedFolder = Self.folder(fromStoredText: typedText) else { return false }
        choose(typedFolder, inVault: vaultIdentifier)
        return true
    }

    /// Takes a folder of the vault, the vault folder itself included. It is the one of every vault.
    private func choose(_ chosenFolder: VaultPath, inVault vaultIdentifier: UUID?) {
        guard chosenFolder != folder(inVault: vaultIdentifier) else { return }
        if chosenFolder == folder {
            // Only this vault's was another one.
            if let vaultIdentifier { keepFolder(nil, inVault: vaultIdentifier) }
            return
        }
        folder = chosenFolder
        defaults.set(Self.shownText(of: chosenFolder), forKey: Key.folder)
        foldersAfterMoves = [:]
        defaults.removeObject(forKey: Key.foldersAfterMoves)
    }

    /// Follows a renamed or moved folder of a vault, whose stickers vanished from the list. The other vaults keep theirs.
    /// - Parameter isThere: Whether the vault has an item at a path now. The setting may be typed in other capitals than the
    ///   folder, but a disk that tells capitals apart can have the folder typed as well, which did not move.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath, inVault vaultIdentifier: UUID, isThere: (VaultPath) -> Bool = { _ in false }) {
        let previousFolder = folder(inVault: vaultIdentifier)
        let placeAsTyped = Self.beginning(of: previousFolder, naming: oldPath)
        guard previousFolder != .root, placeAsTyped == oldPath || !isThere(placeAsTyped),
              let movedFolder = try? previousFolder.replacingPrefix(placeAsTyped, with: newPath), // No place for it: it stays.
              movedFolder != previousFolder else { return }
        keepFolder(movedFolder == folder ? nil : movedFolder, inVault: vaultIdentifier)
    }

    /// The part of `folder` that names `item` in whatever capitals; `item` itself when none does.
    private static func beginning(of folder: VaultPath, naming item: VaultPath) -> VaultPath {
        guard !item.rawValue.isEmpty else { return item }
        var beginning = folder
        while !beginning.rawValue.isEmpty {
            if beginning.rawValue.compare(item.rawValue, options: .caseInsensitive) == .orderedSame { return beginning }
            beginning = beginning.parent
        }
        return item
    }

    private func keepFolder(_ movedFolder: VaultPath?, inVault vaultIdentifier: UUID) {
        foldersAfterMoves[vaultIdentifier.uuidString] = movedFolder.map(Self.shownText(of:))
        defaults.set(foldersAfterMoves, forKey: Key.foldersAfterMoves)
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
