/**
 * File: WorkspacePropertyPictures.swift
 * -------------------------------------
 * Layer: UI
 * Description: Pictures and files in a note's property: the vault's pictures its picker lists, and saving, linking and
 *              writing what is chosen, pasted or dropped, as one edit of the note's text as it is once everything is saved.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// Pictures the picker reads at a time: several screens of an iPad.
    private static let picturesPerPage = 120

    /// What the picture picker of the properties of `session`'s note needs.
    func propertyPictureAccess(for session: MarkdownSession) -> PropertyPictureAccess {
        PropertyPictureAccess(
            request: session.propertyPictures,
            holdsPicturesInTheVault: { [weak self] name in await self?.holdsPicturesInTheVault(propertyNamed: name) },
            picturesOfTheNote: { [weak self, weak session] in
                guard let self, let session else { return [] }
                return await filesLinked(inNoteAt: session.path, picturesOnly: true).filter { path in DocumentKind(path: path) == .image }
            },
            newestPictures: { [weak self] end in await self?.newestPictures(after: end, limit: Self.picturesPerPage) ?? NewestFilesPage(files: [], end: nil) },
            picturesMatching: { [weak self] query in await self?.vaultPictures(matching: query) ?? [] },
            linkedFiles: { [weak self, weak session] key in
                guard let self, let session else { return [] }
                return await filesLinked(inProperty: key, of: session)
            },
            add: { [weak self, weak session] files, pick in
                guard let self, let session else { return }
                await add(files, to: pick, of: session)
            },
            fileOfPicture: { [weak self, weak session] picture in
                guard let self, let session else { return nil }
                return await resolveLink(picture.target, from: session.path, isWiki: picture.isWiki)
            },
            vaultRoot: session.vaultRoot,
            removeIfJustAdded: { [weak session] key in session?.removePropertyIfJustAdded(key) },
            report: { [weak self] error in self?.errorMessage.report(error) })
    }

    /// The vault's pictures by the time they last changed; none while there is no index or it cannot answer.
    func newestPictures(after end: NewestFilesPage.End? = nil, limit: Int) async -> NewestFilesPage {
        let page = try? await index?.newestFiles(withExtensions: DocumentKind.imageFileExtensions, after: end, limit: limit) // As without an index.
        return page ?? NewestFilesPage(files: [], end: nil)
    }

    private func holdsPicturesInTheVault(propertyNamed name: String) async -> Bool? {
        let values = await propertySuggestions.vaultValues(name, "", PropertySuggestions.maximumCountUnderField)
        return PropertyPictures.holdsPictures(vaultValues: values.map { value in (value: value.value, fileCount: value.fileCount) })
    }

    private func filesLinked(inProperty key: String, of session: MarkdownSession) async -> [VaultPath] {
        let items: [String] = switch session.propertyValue(of: key) {
        case .list(let items): items
        case .text(let text): [text]
        case .empty, .number, .checkbox, .date, .dateTime, .unsupported, nil: []
        }
        var files: [VaultPath] = []
        for link in items.compactMap(PropertyPictures.link(in:)) {
            if let path = await resolveLink(link.target, from: session.path, isWiki: link.isWiki) { files.append(path) }
        }
        return files
    }

    /// Links `files` in a property, those from outside the vault once they are saved where it keeps attachments. The note is
    /// written once, for all of them, and against its text at that moment: saving a photo takes a while.
    func add(_ addedFiles: [PropertyAddedFile], to pick: PropertyPicturePick, of session: MarkdownSession) async {
        // The files a cover does not take are not saved either.
        let files = !pick.takesSeveral && PropertyPictures.holdsOnlyOne(pick.key) ? Array(addedFiles.prefix(1)) : addedFiles
        var paths: [VaultPath] = []
        for file in files {
            do {
                switch file {
                case .vaultFile(let path): paths.append(path)
                case .contents(let data, let fileExtension):
                    let stem = PropertyPictures.fileStem(forProperty: pick.key, ofNoteNamed: session.path.stem)
                    paths.append(try await savedAttachment(data, stem: stem, fileExtension: fileExtension, of: session))
                case .file(let location): paths.append(try await copiedAttachment(from: location, of: session))
                }
            } catch { errorMessage.report(error) } // The others are still added.
        }
        guard !paths.isEmpty else { return }
        let hasNewFile = files.contains { file in if case .vaultFile = file { false } else { true } }
        await link(paths, in: pick, of: session, hasNewFile: hasNewFile)
    }

    private func link(_ paths: [VaultPath], in pick: PropertyPicturePick, of session: MarkdownSession, hasNewFile: Bool) async {
        var links: [String] = []
        for path in paths { links.append(await linkText(to: path, inProperty: pick.key, of: session)) }
        let declaredType = NoteProperties.type(declaredFor: pick.key, in: session.declaredPropertyTypes)
        var startsList = declaredType == .multitext
        if declaredType == nil { startsList = await propertySuggestions.type(ofName: pick.key) == .multitext }
        // The note can have closed, or changed in another app, while its files were saved.
        guard isOpenHere(session), !session.hasExternalConflict else {
            let names = paths.map { path in "“\(path.name)”" }.formatted(.list(type: .and))
            let reason = session.hasExternalConflict ? "the note was changed in another app" : "the note is no longer open"
            messages.tell((hasNewFile ? "Saved in the vault: " : "Not linked: ") + names + ". The property “\(pick.key)” is as it was, because \(reason).",
                          ofWrittenWork: hasNewFile)
            return
        }
        do {
            let becameList = try session.linkFiles(links, inProperty: pick.key, addsToList: pick.takesSeveral, startsList: startsList)
            // Obsidian has one type for a name, and would report a list where the type is text.
            if becameList, declaredType == .text { await setPropertyType(.multitext, forKey: pick.key) }
        } catch { errorMessage.report(error) }
        await saveInsertion(in: session)
    }

    /// The cover's own form for the note's cover, whose plugins read the whole path.
    private func linkText(to path: VaultPath, inProperty key: String, of session: MarkdownSession) async -> String {
        guard key.lowercased() != NoteBanner.propertyKey else { return NoteBanner.linkText(to: path.rawValue) }
        return await propertyLink(to: path, from: session.path)
    }
}

// MARK: Saving

extension WorkspaceModel {
    /// Saves bytes as an attachment of the note, without a word of it in the note yet.
    func savedAttachment(_ data: Data, stem: String, fileExtension: String, of session: MarkdownSession) async throws -> VaultPath {
        // The note's own vault: another one can have opened in the window since the picture was asked for.
        let store = session.store
        let directory = try await attachmentDirectory(for: await session.pathOnceMoved(), store: store)
        let path = try await saveUnderFreeName(data, in: directory, stem: stem, fileExtension: fileExtension, store: store)
        await showSavedAttachment(path, in: store)
        return path
    }

    /// Copies a file from outside into the note's attachment folder; one of the vault stays where it is.
    func copiedAttachment(from source: URL, of session: MarkdownSession) async throws -> VaultPath {
        let store = session.store
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        if let vaultFile = Self.vaultFile(at: source, inVaultAt: store.root) { return vaultFile }
        let directory = try await attachmentDirectory(for: await session.pathOnceMoved(), store: store)
        let path = try await freeAttachmentPath(in: directory, stem: source.deletingPathExtension().lastPathComponent,
                                                fileExtension: source.pathExtension, store: store)
        let destination = try path.url(in: store.root)
        let writer = store.writer
        _ = try await workUnderWay.copies.including {
            try await Task.detached { try writer.copy(from: source, to: destination, expecting: .absent) }.value
        }
        await showSavedAttachment(path, in: store)
        return path
    }

    private func showSavedAttachment(_ path: VaultPath, in store: VaultStore) async {
        guard self.store?.root == store.root else { return }
        refreshIndex(for: [path])
        await showInListings(path)
    }
}
