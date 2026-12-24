/**
 * File: WorkspacePictureRows.swift
 * --------------------------------
 * Layer: UI
 * Description: Several photos picked at once on the phone: each saved in the vault's attachment folder, then all
 *              embedded on one line, which the phone draws as a grid (`PictureRows`), as one change Undo takes back.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// A picture read from a picker, before it is saved.
struct PickedPicture {
    let data: Data
    let stem: String
    let fileExtension: String
}

extension WorkspaceModel {
    /// Saves `pictures` as attachments of the note, in order, and embeds them at the cursor on one
    /// line, separated by a space (`PictureRows.rowText`): plain Markdown Obsidian draws side by
    /// side. A picture that cannot be saved is left out and the person told. Returns how many
    /// were embedded.
    @discardableResult
    func savePictureRow(_ pictures: [PickedPicture], into session: MarkdownSession) async -> Int {
        guard let store else { return 0 }
        let textWhenChosen = session.text
        do {
            let settings = try await store.settings()
            let directory = try resolver.directory(for: settings.attachmentLocation, note: await session.pathOnceMoved())
            try await store.createDirectory(directory)
            var savedPaths: [VaultPath] = []
            var embeds: [String] = []
            for picture in pictures {
                do {
                    let path = try await saveUnderFreeName(picture.data, in: directory, stem: picture.stem, fileExtension: picture.fileExtension, store: store)
                    savedPaths.append(path)
                    embeds.append(await embed(for: path, in: session.path, settings: settings))
                } catch { errorMessage.report(error) }
            }
            guard let firstPath = savedPaths.first else { return 0 }
            await insertEmbed(PictureRows.rowText(of: embeds), of: firstPath, into: session, at: nil, chosenIn: textWhenChosen)
            refreshIndex(for: savedPaths)
            for path in savedPaths { await showInListings(path) }
            return savedPaths.count
        } catch {
            errorMessage.report(error)
            return 0
        }
    }
}
