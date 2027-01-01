/**
 * File: WorkspaceFileImports.swift
 * --------------------------------
 * Layer: UI
 * Description: Files brought into the vault from outside it, by a drop, the file picker or another app's Open in.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// Copies files chosen outside the vault into `directory`, each under a free name, as
    /// Goodnotes' Import does. The originals stay where they are. A file or folder an importer
    /// takes goes to it: Goodnotes and Notability notebooks and folders of them to the notebook
    /// import (while its core plugin is on; a folder without a notebook in it is copied whole), ZIP
    /// archives to their unpacking (`archiveFileImporter`), then the importers of
    /// `DroppedFileImporters`; a text file becomes a note. A file that fails is
    /// reported; the others are still copied.
    /// - Parameter stagedCopies: Temporary copies of dropped files that `chosenSources` point into. Each is removed when
    ///   the import is done with it: when its importer returns, at the end of this call, or, for a notebook being
    ///   converted, only when that conversion has ended, since it reads it long after this call returns. The
    ///   conversion's end says nothing about the other files of the drop, which this call may still be copying.
    /// - Parameter importers: Asked after the notebook import and the archives and before the plain copy, as
    ///   `DroppedFileImporters.registered` is.
    /// - Parameter zipArchives: Whether a ZIP archive is unpacked, or copied as the file it is (one found inside an archive).
    /// - Returns: The files the plain copy made; a notebook being converted, or an archive unpacked, is not among them.
    @discardableResult
    func importFiles(from chosenSources: [URL], into directory: VaultPath, stagedCopies: DroppedFileBatch? = nil,
                     importers: [FileTypeImporter] = DroppedFileImporters.registered,
                     zipArchives: ZipArchiveHandling = .unpacked) async -> [VaultPath] {
        // Graphite quit in the middle of a drop of many files left the rest of them out without a word.
        await workUnderWay.copies.including {
            await importFilesNow(from: chosenSources, into: directory, stagedCopies: stagedCopies, importers: importers, zipArchives: zipArchives)
        }
    }

    private func importFilesNow(from chosenSources: [URL], into directory: VaultPath, stagedCopies: DroppedFileBatch?,
                                importers: [FileTypeImporter], zipArchives: ZipArchiveHandling) async -> [VaultPath] {
        var copiesThisCallRemoves = stagedCopies ?? DroppedFileBatch(files: [])
        defer { copiesThisCallRemoves.discard() }
        guard let vault = importDestinationVault else { return [] }
        // A drop whose files never came.
        if let stagedCopies, stagedCopies.files.isEmpty, chosenSources.isEmpty {
            errorMessage = "The dropped files could not be read, so nothing was added."
            return []
        }
        let ownImporters = [notebookFileImporter, zipArchives.unpacksArchives ? archiveFileImporter : nil].compactMap(\.self)
        let foldersToCopy = await foldersWithoutNotebooks(among: chosenSources)
        let routing = DroppedFileImporters.route(chosenSources.filter { source in !foldersToCopy.contains(source) }, through: ownImporters + importers)
        var failedNames: [String] = []
        for routed in routing.routed {
            // An importer works on the open vault, which another may have replaced meanwhile.
            guard store === vault.store else {
                failedNames += routed.files.map(\.lastPathComponent)
                continue
            }
            let copies = copiesThisCallRemoves.split(at: routed.files)
            copiesThisCallRemoves = copies.others
            await routed.importer.importFiles(routed.files, directory, copies.atLocations).discard()
        }
        let copied = await copyIntoVault(foldersToCopy + routing.remaining, into: directory, of: vault)
        failedNames += copied.failedNames
        if !copied.importedPaths.isEmpty, store === vault.store {
            // Refreshing a folder's own path indexes nothing: a scan of the folder reads the files that came with it.
            let importedFolders = copied.importedPaths.filter { path in isDirectory(path) }
            refreshIndex(for: copied.importedPaths.filter { path in !importedFolders.contains(path) })
            for folder in importedFolders { startIndexing(.folder(folder)) }
            await listings.listAgain()
        }
        if !failedNames.isEmpty {
            errorMessage = "Could not import " + failedNames.map { name in "“\(name)”" }.joined(separator: ", ") + "."
                + (copied.failureReason.map { reason in " " + reason } ?? "")
        }
        // Paths of a vault that was left meanwhile name nothing here, or another file: the caller opens what it is given.
        return store === vault.store ? copied.importedPaths : []
    }

    /// The chosen folders with no Goodnotes or Notability notebook in them, such as a folder of notes, which the notebook
    /// import would leave out whole. Nothing is asked while that import is off: every folder is then copied.
    private func foldersWithoutNotebooks(among sources: [URL]) async -> [URL] {
        guard let notebookFileImporter else { return [] }
        // A notebook that is a package is a folder on the disk, and a notebook all the same.
        let folders = sources.filter { source in
            source.hasDirectoryPath && !notebookFileImporter.fileExtensions.contains(source.pathExtension.lowercased())
        }
        guard !folders.isEmpty else { return [] }
        return await Task.detached(priority: .userInitiated) {
            folders.filter { folder in
                let hasAccess = folder.startAccessingSecurityScopedResource()
                defer { if hasAccess { folder.stopAccessingSecurityScopedResource() } }
                guard let listing = try? NotebookLibraryListing.list(folder) else { return false } // Unreadable: the notebook import says so.
                return listing.notebooks.isEmpty
            }
        }.value
    }

    /// The open vault, for an import that begins now.
    var importDestinationVault: ImportDestinationVault? {
        guard let store, let folderAccess else { return nil }
        return ImportDestinationVault(store: store, folderAccess: folderAccess)
    }

    /// Copies each source into `directory` of `vault` under a free name, a text file as a note, without refreshing the
    /// index or the file list, which the caller does once for all its copies.
    /// - Parameter flushesDriveCache: False when the caller flushes the drive's cache itself once after several folders.
    /// - Returns: With the names of those not copied, why the disk or the folder took nothing, when that is the reason.
    func copyIntoVault(_ sources: [URL], into directory: VaultPath,
                       of vault: ImportDestinationVault,
                       flushesDriveCache: Bool = true) async -> (importedPaths: [VaultPath], failedNames: [String], failureReason: String?) {
        let store = vault.store
        let root = vault.folderAccess.root
        var importedPaths: [VaultPath] = []
        var copiedFiles: [URL] = []
        var failedNames: [String] = [], failureReason: String?
        for source in sources {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
            do {
                try await store.createDirectory(directory)
                let isFolder = try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
                let path = try await freePath(for: source, isFolder: isFolder, in: directory, of: store)
                let destination = try path.url(in: root)
                // A folder that holds this vault would be copied into itself.
                let destinationPath = Self.comparablePath(of: root) + "/" + path.rawValue
                guard !destinationPath.hasPrefix(Self.comparablePath(of: source) + "/") else { throw GraphiteError.invalidPath(source.lastPathComponent) }
                let writer = store.writer
                try await Task.detached {
                    if isFolder {
                        try writer.copyFolder(from: source, to: destination)
                    } else {
                        _ = try writer.copy(from: source, to: destination, expecting: .absent, flushesDriveCache: false)
                    }
                }.value
                if !isFolder { copiedFiles.append(destination) }
                importedPaths.append(path)
            } catch {
                failedNames.append(source.lastPathComponent)
                failureReason = failureReason ?? WriteFailure.reason(of: error)
            }
        }
        // Once for all of them, before anything says they are in the vault: after each file it was most of a small one's time.
        if flushesDriveCache {
            await Task.detached { [copiedFiles] in AtomicFileWriter.flushToPermanentStorage(foldersOf: copiedFiles) }.value
        }
        return (importedPaths, failedNames, failureReason)
    }

    private func freePath(for source: URL, isFolder: Bool, in directory: VaultPath, of store: VaultStore) async throws -> VaultPath {
        // A folder's name has no extension: "Week 1.2" came in a second time as "Week 1 1.2". A document that is a
        // folder on the disk has one.
        let keepsWholeName = isFolder && !ClosedPackage.isAt(source)
        let stem = keepsWholeName ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        let fileExtension = keepsWholeName ? "" : ImportedFileName.fileExtension(forSourceExtension: source.pathExtension)
        return try await store.uniquePath(directory: directory, stem: stem, extension: fileExtension)
    }
}

/// The vault an import puts its files in: the one open when it began. Copying a folder or unpacking an archive takes a
/// while, and what came after another vault was opened in the window went into that one.
struct ImportDestinationVault {
    let store: VaultStore
    /// Held so that the vault's folder stays accessible until the import ends.
    let folderAccess: FolderAccess
}
