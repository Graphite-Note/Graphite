/**
 * File: VaultStoreStickers.swift
 * ------------------------------
 * Layer: Core
 * Description: Reading and adding to the vault's stickers folder: listing its pictures off the store's actor, and
 *              saving a new sticker as a PNG under a free name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Why a sticker was not saved.
public enum StickerSavingRefusal: LocalizedError, Equatable {
    /// The name cannot be a file's name; the reason says why.
    case unusableName(reason: String)
    /// The name has a character that ends or splits a Wikilink, so `![[name.png]]` would not find the sticker.
    case nameBreaksLinks

    public var errorDescription: String? {
        switch self {
        case .unusableName(let reason): reason
        case .nameBreaksLinks: "A sticker's name cannot contain # ^ [ or ], which would break links to it."
        }
    }
}

/// The vault's stickers folder (`StickerListing`).
extension VaultStore {
    /// The stickers in `folder`, those in `lastUsedNames` first, listed off the store's actor. A folder that is not
    /// there yet holds none; one that cannot be read throws.
    public nonisolated func stickers(in folder: VaultPath, lastUsedNames: [String]) async throws -> [VaultPath] {
        do {
            return StickerListing.stickers(among: try listedChildren(of: folder), lastUsedNames: lastUsedNames)
        } catch where VaultFolderReader.isMissing(folder, in: root, error: error) {
            return []
        }
    }

    /// Writes a new sticker named `name`, or "Sticker" for a blank name, into `folder`, made when missing. An ending
    /// ".png" typed with the name is the file's own. A number is added to a name that is taken; no file is ever replaced.
    /// Returns where it went.
    /// - Parameter wouldTakeLinks: Whether a file of a path would show in a note whose embed means another file of the name;
    ///   such a name gets a number too.
    public func saveSticker(_ pngData: Data, named name: String, in folder: VaultPath,
                            wouldTakeLinks: @Sendable (VaultPath) async -> Bool = { _ in false }) async throws -> VaultPath {
        let stickerName = Self.stickerName(typed: name)
        if let reason = FileNameRules.problem(with: stickerName, isNote: false) { throw StickerSavingRefusal.unusableName(reason: reason) }
        guard stickerName.rangeOfCharacter(from: FileNameRules.linkBreakingCharacters) == nil else { throw StickerSavingRefusal.nameBreaksLinks }
        try createDirectory(folder)
        for number in 0..<Self.maximumStickerNameAttempts {
            let path = try uniquePath(directory: folder, stem: stickerName, extension: "png", firstNumber: number == 0 ? nil : number)
            if await wouldTakeLinks(path) { continue }
            do {
                _ = try save(pngData, at: path, expecting: .absent) // The revision is read again when the file is.
                return path
            } catch GraphiteError.conflict { continue } // Another sticker got the name while the links were asked about.
        }
        let path = try uniquePath(directory: folder, stem: stickerName, extension: "png")
        _ = try save(pngData, at: path, expecting: .absent)
        return path
    }

    /// How many names a new sticker tries, as a new attachment does, before it takes one that is only free in its folder.
    private static let maximumStickerNameAttempts = 20

    private static func stickerName(typed name: String) -> String {
        var typedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if typedName.lowercased().hasSuffix(".png") { typedName = typedName.dropLast(".png".count).trimmingCharacters(in: .whitespacesAndNewlines) }
        return typedName.isEmpty ? StickerListing.defaultStickerName : typedName
    }
}
