/**
 * File: WorkspaceNoteCover.swift
 * ------------------------------
 * Layer: UI
 * Description: Giving a note a cover or a picture icon: a picture from Photos or Files is saved in the note's attachment
 *              folder, as an attachment is, and a picture of the vault is used where it is; it becomes the note's `banner`
 *              or its `icon`. A Genmoji, sticker or Memoji is saved there as a PNG and becomes the icon.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// Where the cover pickers of `session`'s note hand the picture chosen, which becomes its cover or its icon.
    func coverDestination(for session: MarkdownSession, purpose: NotePicturePurpose = .cover) -> NoteCoverDestination {
        NoteCoverDestination(findVaultPictures: { [weak self] query in await self?.vaultPictures(matching: query) ?? [] },
                             savePicture: { [weak self] data, fileExtension in
                                 await self?.saveCover(data, fileExtension: fileExtension, for: session, purpose: purpose)
                             },
                             importPicture: { [weak self] location in await self?.importCover(from: location, for: session, purpose: purpose) },
                             useVaultPicture: { [weak self] path in self?.usePicture(path, for: session, purpose: purpose) },
                             report: { [weak self] error in self?.errorMessage.report(error) })
    }

    /// Saves a picked picture's bytes in the note's attachment folder, named after the note, and makes it the cover.
    func saveCover(_ data: Data, fileExtension: String, for session: MarkdownSession, purpose: NotePicturePurpose = .cover) async {
        guard let store else { return }
        do {
            let directory = try await attachmentDirectory(for: session.path, store: store)
            let stem = purpose == .cover ? Self.coverStem(for: session.path) : Self.iconStem(for: session.path)
            let path = try await saveUnderFreeName(data, in: directory, stem: stem, fileExtension: fileExtension, store: store)
            refreshIndex(for: [path])
            usePicture(path, for: session, purpose: purpose)
        } catch { errorMessage.report(error) }
    }

    /// Copies a picture chosen in Files into the note's attachment folder and makes it the cover.
    func importCover(from source: URL, for session: MarkdownSession, purpose: NotePicturePurpose = .cover) async {
        guard let store, let root = folderAccess?.root else { return }
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        do {
            let directory = try await attachmentDirectory(for: session.path, store: store)
            let path = try await freeAttachmentPath(in: directory, stem: source.deletingPathExtension().lastPathComponent,
                                                    fileExtension: source.pathExtension, store: store)
            let destination = try path.url(in: root)
            let writer = store.writer
            _ = try await Task.detached { try writer.copy(from: source, to: destination, expecting: .absent) }.value
            refreshIndex(for: [path])
            usePicture(path, for: session, purpose: purpose)
        } catch { errorMessage.report(error) }
    }

    /// Saves a Genmoji, sticker or Memoji as a PNG of its largest size in the note's attachment folder, named as a picked
    /// icon is ("Trip to Lisbon icon.png"), and makes it the note's icon (`icon: "[[picture]]"`): through the note's
    /// editor when it is open, so it can be undone there (`setIcon(_:ofNoteAt:)`).
    func saveStickerIcon(_ sticker: StickerPicture, forNoteAt note: VaultPath) async {
        guard let store else { return }
        do {
            let pngData = try await Task.detached(priority: .userInitiated) { try sticker.pngData() }.value
            let directory = try await attachmentDirectory(for: note, store: store)
            let path = try await saveUnderFreeName(pngData, in: directory, stem: Self.iconStem(for: note), fileExtension: "png", store: store)
            refreshIndex(for: [path])
            await setIcon(.picture(.vaultFile(linkTarget: path.rawValue)), ofNoteAt: note)
        } catch { errorMessage.report(error) }
    }

    /// Makes a picture of the vault the note's cover, or its icon (`icon: "[[picture]]"`, as the Notion importer writes a
    /// page's picture icon), as one edit of the note that can be undone.
    func usePicture(_ picture: VaultPath, for session: MarkdownSession, purpose: NotePicturePurpose = .cover) {
        // Saving takes a moment; a note closed or reopened meanwhile has a session of its own.
        guard isOpenHere(session) else {
            let made = purpose == .cover ? "the cover" : "the icon"
            errorMessage = "“\(picture.rawValue)” was saved, but its note is no longer open, so it was not made \(made)."
            return
        }
        do {
            switch purpose {
            case .cover: try session.setCover(picture)
            case .icon: try session.setIcon(.picture(.vaultFile(linkTarget: picture.rawValue)))
            }
        } catch { errorMessage.report(error) }
    }

    /// The picture a cover or a picture icon names, found from the note's folder as an embed is; nil when no picture of
    /// the vault answers it. While the vault is still being read it is looked for again as the scan goes on: a note shown
    /// first in a new vault said "Cover not found" for as long as it was open.
    func notePicture(_ source: NoteBanner.Source, from notePath: VaultPath) async -> ReadingCover.Picture? {
        switch source {
        case .webAddress(let address): return .webAddress(address)
        case .vaultFile(let linkTarget):
            let link = NoteBanner.pictureLink(toTarget: linkTarget)
            var foundPath = await resolveLink(link.target, from: notePath, isWiki: link.isWiki)
            while foundPath == nil, !hasCompletedIndexScan, !Task.isCancelled {
                await indexScanAdvance(atMost: Self.longestWaitBetweenPictureLookups)
                foundPath = await resolveLink(link.target, from: notePath, isWiki: link.isWiki)
            }
            guard let path = foundPath, DocumentKind(path: path) == .image,
                  let root = folderAccess?.root, let location = try? path.url(in: root) else { return nil } // Outside the vault: none.
            return .vaultFile(path: path, location: location)
        }
    }

    /// A scan that was stopped reports nothing more, so the picture is also looked for after this long.
    private static let longestWaitBetweenPictureLookups = Duration.seconds(10)

    /// The file name a picked cover is saved under: "Trip to Lisbon cover".
    static func coverStem(for note: VaultPath) -> String {
        "\(note.stem) cover"
    }

    /// The file name a picked icon is saved under: "Trip to Lisbon icon".
    static func iconStem(for note: VaultPath) -> String {
        "\(note.stem) icon"
    }

    private func attachmentDirectory(for note: VaultPath, store: VaultStore) async throws -> VaultPath {
        let settings = try await store.settings()
        let directory = try resolver.directory(for: settings.attachmentLocation, note: note)
        try await store.createDirectory(directory)
        return directory
    }
}
