/**
 * File: VaultStoreFolderStyles.swift
 * ----------------------------------
 * Layer: Core
 * Description: Graphite's folder colors and symbols, read and written as bookmarks are.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import Foundation
import CryptoKit

/// Graphite's folder colors and symbols, read and written as bookmarks are.
extension VaultStore {
    /// Graphite's folder colors and symbols (`.obsidian/graphite-folder-styles.json`); none when missing.
    public nonisolated func folderStyles() async throws -> FolderStyleList {
        try await readSettingsFile(at: FolderStyleList.configurationPath, as: FolderStyleList.init(configurationData:))
    }

    /// Changes the folder styles, keeping what other builds wrote. A vault gets the file only
    /// once there is a style to keep; an unchanged list leaves the file as it was.
    public func updateFolderStyles(_ change: (inout FolderStyleList) -> Void) throws -> FolderStyleList {
        var updated = FolderStyleList()
        if try configurationData(at: FolderStyleList.configurationPath) == nil {
            change(&updated)
            if updated.styles.isEmpty { return updated }
            updated = FolderStyleList()
        }
        var picturesBefore: Set<VaultPath> = []
        try saveConfiguration(at: FolderStyleList.configurationPath) { existingData in
            let existing = try FolderStyleList(configurationData: existingData)
            updated = existing
            picturesBefore = existing.pictures
            change(&updated)
            if updated == existing, let existingData { return existingData }
            return try updated.configurationData()
        }
        try? removeFolderPictures(picturesBefore.subtracting(updated.pictures), unlessNamedIn: updated) // The styles are saved; what stays is a small file.
        bringBackPictures(of: updated)
        return updated
    }

    /// Saves a folder's picture as a PNG in `FolderPicture.directory`, named after its content
    /// so the same picture is kept once, and returns where it is.
    public func saveFolderPicture(_ pngData: Data) throws -> VaultPath {
        let directory = try VaultPath(FolderPicture.directory)
        try createDirectory(directory)
        let name = SHA256.hash(data: pngData).prefix(Self.pictureNameBytes).map { byte in String(format: "%02x", byte) }.joined()
        let path = try directory.appending(name + ".png")
        if try !fileExists(path) { _ = try save(pngData, at: path, expecting: .absent) }
        return path
    }

    /// The bytes of a picture's content hash its file name keeps: 16 hexadecimal digits.
    private static let pictureNameBytes = 8

    /// Moves the pictures a change of the styles took from their last folder to the vault's `.trash`: only files Graphite
    /// named, so a file put there by hand stays. A picture no style named before the change stays too, as sync can bring a
    /// picture before the style that uses it. Never deleted for good: another device may have given the picture to a folder
    /// meanwhile, and `bringBackPictures` puts it back once that style arrives.
    private func removeFolderPictures(_ replacedPictures: Set<VaultPath>, unlessNamedIn styles: FolderStyleList) throws {
        guard !replacedPictures.isEmpty else { return }
        // The file's whole text: an entry of another build that this one cannot read may use the same picture.
        let stylesText = String(decoding: try styles.configurationData(), as: UTF8.self)
        for picture in replacedPictures where Self.isSavedPictureName(picture.name) && !stylesText.contains(picture.name) {
            guard try fileExists(picture) else { continue }
            // The name says the content, so the one already in the trash is the same picture.
            _ = try delete(picture, method: fileExists(Self.trashedPicture(picture)) ? .permanent : .vaultTrash)
        }
    }

    /// Puts back the pictures these styles name that are not in their place but in the vault's `.trash`.
    public func bringBackPictures(of styles: FolderStyleList) {
        for picture in styles.pictures where Self.isSavedPictureName(picture.name) {
            try? bringBackPicture(picture) // It stays in the trash, and is tried again when the styles are next loaded or changed.
        }
    }

    private func bringBackPicture(_ picture: VaultPath) throws {
        let trashedPicture = try Self.trashedPicture(picture)
        guard try !fileExists(picture), try fileExists(trashedPicture) else { return }
        try moveOnActor(trashedPicture, to: picture)
    }

    /// Where `delete(_:method:)` puts a folder's picture in the vault's trash.
    private static func trashedPicture(_ picture: VaultPath) throws -> VaultPath {
        try VaultPath(".trash").appending(picture.name)
    }

    static func isSavedPictureName(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        return (name as NSString).pathExtension == "png" && stem.count == pictureNameBytes * 2 && stem.allSatisfy(\.isHexDigit)
    }

    /// Moves a folder-color file this build cannot read to a free name beside it, such as
    /// `.obsidian/graphite-folder-styles.unreadable.json`, so it is kept as it is and
    /// Graphite can start a new one. Returns where it went.
    public func moveFolderStylesAside() throws -> VaultPath {
        let path = try VaultPath(FolderStyleList.configurationPath)
        let keptCopy = try uniquePath(directory: path.parent, stem: FolderStyleList.unreadableCopyStem, extension: "json")
        try moveOnActor(path, to: keptCopy)
        return keptCopy
    }
}
