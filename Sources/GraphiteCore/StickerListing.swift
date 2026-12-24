/**
 * File: StickerListing.swift
 * --------------------------
 * Layer: Core
 * Description: Which files of the stickers folder are stickers, and the order they are offered in: the last used first,
 *              then the others by name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The rules of the stickers folder. A sticker is an ordinary picture in it; nothing else is kept about one.
public enum StickerListing {
    /// The folder stickers are kept in until another is named in Settings.
    public static let defaultFolder = (try? VaultPath("Stickers")) ?? .root // A plain word is a valid path.
    /// The name a sticker is saved under when none is typed.
    public static let defaultStickerName = "Sticker"
    /// File names remembered as used at most.
    public static let maximumRememberedNames = 100

    /// The pictures among a folder's `entries` that a page can take, those named in `lastUsedNames` first, in that
    /// order, then the others in the order of `entries`.
    public static func stickers(among entries: [VaultEntry], lastUsedNames: [String]) -> [VaultPath] {
        let pictures = entries.filter { entry in !entry.isDirectory && isSticker(entry.path) }.map(\.path)
        let placesByName = Dictionary(lastUsedNames.enumerated().map { place, name in (name, place) }, uniquingKeysWith: min)
        let used = pictures.compactMap { picture in placesByName[picture.name].map { place in (place: place, picture: picture) } }
            .sorted { first, second in first.place < second.place }.map(\.picture)
        return used + pictures.filter { picture in placesByName[picture.name] == nil }
    }

    /// The names to remember once `name` was used: it goes first, each name is kept once, and the oldest are dropped.
    public static func rememberedNames(_ names: [String], afterUsing name: String) -> [String] {
        Array(([name] + names.filter { rememberedName in rememberedName != name }).prefix(maximumRememberedNames))
    }

    /// Whether a page can take the file as a picture: an image, but no SVG, which ImageIO does not decode.
    private static func isSticker(_ path: VaultPath) -> Bool {
        DocumentKind(path: path) == .image && path.fileExtension.lowercased() != "svg"
    }
}
