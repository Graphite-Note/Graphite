/**
 * File: WorkspaceOpenedFiles.swift
 * --------------------------------
 * Layer: UI
 * Description: Files opened in Graphite from another app (Open in, Files, AirDrop, the Finder's Open With, the Dock):
 *              a file of a known vault is opened in that vault, any other is copied at once, then imported into the open
 *              vault, or into the vault the person chooses.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// Files opened in Graphite while no vault was open and several are known: they wait, copied, for the person to
/// choose the vault they go into (`OpenedFilesVaultChoiceDialog`). One object, so a file opened while the question is
/// on screen joins the files the shown question answers for, and the question is answered once.
@MainActor
final class OpenedFilesAwaitingVault: Identifiable {
    /// The staged copies, removed once imported or when the choice is cancelled.
    fileprivate(set) var files: DroppedFileBatch
    fileprivate var isAnswered = false

    init(files: DroppedFileBatch) {
        self.files = files
    }

    /// The file's name, or how many files there are.
    var description: String { Self.description(of: files) }

    /// The file's name in quotes, or how many files there are.
    static func description(of files: DroppedFileBatch) -> String {
        files.files.count == 1 ? "“\(files.files[0].location.lastPathComponent)”" : "\(files.files.count.formatted()) files"
    }
}

/// A file opened in Graphite from another app arrives as a file URL where a `graphite://` link arrives (`handle(_:)`):
/// the scene's `onOpenURL`, on iOS and on the Mac, queued there until the window's vault has reopened at launch. Graphite
/// opens a file of a vault it knows in that vault. Any other file it imports into its vault rather than editing it where
/// it is, as Goodnotes' Open in does: the file is copied into
/// a staging folder at once (`OpenedFileStaging`), then imported as Import imports a chosen file, into the vault's
/// folder for new files: a Goodnotes or Notability notebook converted, a ZIP archive unpacked with its folders kept
/// (`archiveFileImporter`), any other file copied, a text file as a note. A single file copied is opened.
extension WorkspaceModel {
    /// Files opened together arrive at the same moment: each is looked at, and a file of no vault copied, at once, but
    /// they are shown and imported one after another. Files of two vaults otherwise asked for both at a time, and one was
    /// given up with a word about a vault chosen meanwhile; a file of no vault went into whichever was open just then.
    /// - Parameter inboxFolder: Where iOS leaves the copies it hands over.
    func importOpenedFile(_ file: URL, inboxFolder: URL? = OpenedFileStaging.inboxFolder()) async {
        let reading = Task { await readOpenedFile(file, inboxFolder: inboxFolder) }
        let earlierFile = lastOpenedFile
        let turn = Task {
            let openedFile = await reading.value
            await earlierFile?.value
            await showOrImport(openedFile)
        }
        lastOpenedFile = turn
        await turn.value
    }

    /// A file another app opened, once Graphite knows whose it is.
    private enum OpenedFile {
        /// A file of the open vault or of another known one, shown where it is.
        case inKnownVault(URL)
        /// A copy of a file of no vault, to import.
        case staged(DroppedFileBatch)
        case unreadable(name: String)
    }

    private func readOpenedFile(_ file: URL, inboxFolder: URL?) async -> OpenedFile {
        // The copy iOS hands over lies in Graphite's own Documents folder, which can be a vault itself: it is no file of it.
        let isHandedOverCopy = inboxFolder.map { folder in OpenedFileStaging.isInside(file, folder: folder) } ?? false
        if !isHandedOverCopy {
            if vaultPath(for: file) != nil { return .inKnownVault(file) }
            if await knownVault(holding: file) != nil { return .inKnownVault(file) }
        }
        let staging = await Task.detached(priority: .userInitiated) { Result { try OpenedFileStaging.stage(file, inboxFolder: inboxFolder) } }.value
        guard case .success(let staged) = staging else { return .unreadable(name: file.lastPathComponent) }
        return .staged(DroppedFileBatch(files: [DroppedFile(location: staged.copy, stagingFolder: staged.folder)]))
    }

    private func showOrImport(_ openedFile: OpenedFile) async {
        switch openedFile {
        case .inKnownVault(let file):
            if await followInWindowWithItsVault(file) { return }
            // Already in the open vault (shared from Graphite's own folder in Files): it is shown, not copied again.
            if let path = vaultPath(for: file) {
                _ = await open(path)
                return
            }
            // In another vault Graphite knows, which no window has open (`followInWindowWithItsVault`): it opens with the file.
            // The copy that went into the open vault instead got everything written from then on.
            guard let (vault, path) = await knownVault(holding: file) else { return }
            if let shownPath = await openVault(vault, forLinkTo: path) { _ = await open(shownPath) }
        case .staged(let files):
            if store == nil, await !openVault(forOpenedFiles: files) { return }
            await importStagedOpenedFiles(files)
        case .unreadable(let name):
            errorMessage = "Graphite could not read “\(name)”, so it was not imported."
        }
    }

    /// The known vault whose folder holds the file at `location`, and the file's path in it. Of a vault and one inside it,
    /// the inner one, as in Obsidian. When none was last seen around the file, each is looked for where its folder is now:
    /// a file of a vault renamed while Graphite was closed is still its file. The usual answer comes without a wait, in
    /// which a vault chosen after the link would be opened before the link's.
    func knownVault(holding location: URL) async -> (vault: KnownVault, path: VaultPath)? {
        let vaults = vaultLibrary.vaults
        let filePath = Self.comparablePath(of: location)
        if let match = Self.innermostVault(holding: filePath, among: vaults.map { vault in (vault, vault.lastKnownPath) }) { return match }
        return await Task.detached(priority: .userInitiated) {
            let foundVaults = vaults.compactMap { vault in
                VaultLocator.currentFolder(of: vault.location).map { folder in (vault, Self.comparablePath(of: folder)) }
            }
            return Self.innermostVault(holding: filePath, among: foundVaults)
        }.value
    }

    /// Both paths as `comparablePath(of:)` makes them.
    private nonisolated static func innermostVault(holding filePath: String, among vaults: [(KnownVault, String)])
        -> (vault: KnownVault, path: VaultPath)? {
        vaults
            .compactMap { vault, rootPath in vaultPath(forComparablePath: filePath, rootPath: rootPath).map { path in (vault: vault, path: path) } }
            .min { leftMatch, rightMatch in leftMatch.path.rawValue.utf8.count < rightMatch.path.rawValue.utf8.count }
    }

    /// Opens the vault that holds a linked file. The file's path, or nil, with the reason shown, when the vault is not open afterwards.
    func openVault(_ vault: KnownVault, forLinkTo path: VaultPath) async -> VaultPath? {
        do {
            try await openVault(vault)
            guard currentVaultIdentifier == vault.id else {
                reportLinkNotFollowed(into: vault)
                return nil
            }
            return path
        } catch {
            showVaultSwitchProblem("Graphite couldn't open “\(vault.name)”. " + error.localizedDescription, after: error)
            return nil
        }
    }

    /// The person's answer to which vault the waiting files go into; nil cancels, and the copies are removed.
    func importOpenedFiles(_ waiting: OpenedFilesAwaitingVault, into vault: KnownVault?) async {
        if openedFilesAwaitingVault === waiting { openedFilesAwaitingVault = nil }
        guard !waiting.isAnswered else { return }
        waiting.isAnswered = true
        guard let vault else { return waiting.files.discard() }
        guard await open(vault, forOpenedFiles: waiting.files) else { return }
        await importStagedOpenedFiles(waiting.files)
    }

    /// With no vault open: opens the only known vault, or asks which when several are known (and returns false, the
    /// files waiting for the answer); with none, says to make one first.
    private func openVault(forOpenedFiles files: DroppedFileBatch) async -> Bool {
        let knownVaults = vaultLibrary.vaults
        guard knownVaults.count <= 1 else {
            if let waiting = openedFilesAwaitingVault, !waiting.isAnswered {
                waiting.files = DroppedFileBatch(files: waiting.files.files + files.files)
            } else {
                openedFilesAwaitingVault = OpenedFilesAwaitingVault(files: files)
            }
            return false
        }
        guard let vault = knownVaults.first else {
            errorMessage = "Open or create a vault, then open \(OpenedFilesAwaitingVault.description(of: files)) in Graphite again."
            files.discard()
            return false
        }
        return await open(vault, forOpenedFiles: files)
    }

    private func open(_ vault: KnownVault, forOpenedFiles files: DroppedFileBatch) async -> Bool {
        let filesDescription = OpenedFilesAwaitingVault.description(of: files)
        do { try await openVault(vault) } catch {
            errorMessage = "Graphite couldn't open “\(vault.name)”, so \(filesDescription) was not imported. Open the vault and try again."
            files.discard()
            return false
        }
        guard currentVaultIdentifier == vault.id, store != nil else {
            // Another vault was chosen meanwhile: the files go into none rather than into the wrong one.
            errorMessage = "Another vault was chosen while “\(vault.name)” opened, so \(filesDescription) was not imported. Open it again."
            files.discard()
            return false
        }
        return true
    }

    private func importStagedOpenedFiles(_ files: DroppedFileBatch) async {
        let directory = directoryForFilesAskedForFromOutside
        for file in files.files {
            // A ZIP archive is unpacked by the importers by file type, as an archive chosen with Import is.
            let staged = DroppedFileBatch(files: [file])
            let importedPaths = await importFiles(from: [file.location], into: directory, stagedCopies: staged)
            if files.files.count == 1, importedPaths.count == 1 { _ = await open(importedPaths[0]) }
        }
    }
}
