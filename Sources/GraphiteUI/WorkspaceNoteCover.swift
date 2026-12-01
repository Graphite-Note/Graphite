/**
 * File: WorkspaceNoteCover.swift
 * ------------------------------
 * Layer: UI
 * Description: Giving a note a cover: a picture from Photos or Files is saved in the note's attachment folder, as an
 *              attachment is, and a picture of the vault is used where it is; either becomes the note's `banner`.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Where the cover pickers of `session`'s note hand the picture chosen.
    func coverDestination(for session: MarkdownSession) -> NoteCoverDestination {
        NoteCoverDestination(findVaultPictures: { [weak self] query in await self?.vaultPictures(matching: query) ?? [] },
                             savePicture: { [weak self] data, fileExtension in await self?.saveCover(data, fileExtension: fileExtension, for: session) },
                             importPicture: { [weak self] location in await self?.importCover(from: location, for: session) },
                             useVaultPicture: { [weak self] path in self?.useCover(path, for: session) },
                             report: { [weak self] error in self?.errorMessage.report(error) })
    }

    /// Saves a picked picture's bytes in the note's attachment folder, named after the note, and makes it the cover.
    func saveCover(_ data: Data, fileExtension: String, for session: MarkdownSession) async {
        guard let store else { return }
        do {
            let directory = try await attachmentDirectory(for: session.path, store: store)
            let path = try await saveUnderFreeName(data, in: directory, stem: Self.coverStem(for: session.path), fileExtension: fileExtension, store: store)
            refreshIndex(for: [path])
            useCover(path, for: session)
        } catch { errorMessage.report(error) }
    }

    /// Copies a picture chosen in Files into the note's attachment folder and makes it the cover.
    func importCover(from source: URL, for session: MarkdownSession) async {
        guard let store, let root = folderAccess?.root else { return }
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        do {
            let directory = try await attachmentDirectory(for: session.path, store: store)
            let path = try await store.uniquePath(directory: directory, stem: source.deletingPathExtension().lastPathComponent, extension: source.pathExtension)
            let destination = try path.url(in: root)
            let writer = store.writer
            _ = try await Task.detached { try writer.copy(from: source, to: destination, expecting: .absent) }.value
            refreshIndex(for: [path])
            useCover(path, for: session)
        } catch { errorMessage.report(error) }
    }

    /// Makes a picture of the vault the note's cover, as one edit of the note that can be undone.
    func useCover(_ picture: VaultPath, for session: MarkdownSession) {
        // Saving takes a moment; a note closed or reopened meanwhile has a session of its own.
        guard let openSession = openMarkdownSession(at: session.path), openSession === session else {
            errorMessage = "“\(picture.rawValue)” was saved, but its note is no longer open, so it was not made the cover."
            return
        }
        do { try session.setCover(picture) } catch { errorMessage.report(error) }
    }

    /// The file name a picked cover is saved under: "Trip to Lisbon cover".
    static func coverStem(for note: VaultPath) -> String {
        "\(note.stem) cover"
    }

    private func attachmentDirectory(for note: VaultPath, store: VaultStore) async throws -> VaultPath {
        let settings = try await store.settings()
        let directory = try resolver.directory(for: settings.attachmentLocation, note: note)
        try await store.createDirectory(directory)
        return directory
    }
}
