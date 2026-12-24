/**
 * File: StickerCollection.swift
 * -----------------------------
 * Layer: UI
 * Description: The open vault's stickers, for the PDF views and the drawing editor: listing them, where their files
 *              are, and saving a new one.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The stickers of one open vault: the pictures of the folder named in Settings. Nothing is read until they are asked
/// for, and every read and write is off the main actor.
@MainActor
final class StickerCollection {
    private let store: VaultStore
    private let preferences: StickerPreferences
    /// Told of a sticker's new file, so the file list and the index show it.
    private let stickerWasAdded: (VaultPath) async -> Void
    /// Shows a message in the window, for a save that failed after its form closed.
    private let showProblem: (String) -> Void
    /// The accent of the window's vault, for the form a sticker is named in, which is outside the window's views.
    let accentColor: () -> Color

    init(store: VaultStore, preferences: StickerPreferences, showProblem: @escaping (String) -> Void,
         accentColor: @escaping () -> Color = { .accentColor },
         stickerWasAdded: @escaping (VaultPath) async -> Void) {
        self.store = store
        self.preferences = preferences
        self.showProblem = showProblem
        self.accentColor = accentColor
        self.stickerWasAdded = stickerWasAdded
    }

    /// What the stickers folder is called in a sentence: “Stickers”.
    var folderName: String { preferences.folder == .root ? "the vault folder" : "“\(preferences.folder.rawValue)”" }

    /// The stickers, the last used first.
    func stickers() async throws -> [VaultPath] {
        try await store.stickers(in: preferences.folder, lastUsedNames: preferences.lastUsedNames)
    }

    /// Where a sticker's file is; nil for a path that leads outside the vault.
    func location(of sticker: VaultPath) -> URL? { sticker.pictureLocation(in: store.root) }

    /// The file of a sticker chosen in the grid, which is offered first from now on.
    func take(_ sticker: VaultPath) -> URL? {
        guard let location = location(of: sticker) else { return nil }
        preferences.wasUsed(sticker)
        return location
    }

    func reportFailedSave(_ error: any Error) {
        var message: String?
        message.report(error)
        if let message { showProblem(message) }
    }

    /// Saves the PNG that `makePNG` makes, off the main actor, as a new sticker under a free name for `name`. It is
    /// offered first, as one just used.
    @discardableResult
    func save(named name: String, makePNG: @escaping @Sendable () throws -> Data) async throws -> VaultPath {
        let pngData = try await Task.detached(priority: .userInitiated) { try makePNG() }.value
        let sticker = try await store.saveSticker(pngData, named: name, in: preferences.folder)
        preferences.wasUsed(sticker)
        await stickerWasAdded(sticker)
        return sticker
    }
}

extension EnvironmentValues {
    /// The stickers of the window's vault; nil before a vault is open, which hides every sticker command.
    @Entry var stickers: StickerCollection? = nil
}
