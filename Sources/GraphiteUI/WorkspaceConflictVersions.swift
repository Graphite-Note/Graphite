/**
 * File: WorkspaceConflictVersions.swift
 * -------------------------------------
 * Layer: UI
 * Description: The versions a file provider keeps beside a file: listing them and deciding about them.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// What the Versions sheet opens on.
struct ConflictVersionsRequest: Identifiable {
    let id = UUID()
    let path: VaultPath
}

/// The versions a provider keeps beside a file, and the file as it was when they were
/// listed: a replacement is refused when the file has changed since.
struct ConflictVersionListing: Equatable, Sendable {
    let versions: [FileConflictVersion]
    let currentStamp: FileChangeStamp
}

/// Versions of a file that iCloud or another file provider kept after it was changed in
/// two places: listing them, and the three things the person can do with one (`ConflictVersionTracker`
/// finds the files that have them). Nothing here removes a version unless the person chose it.
extension WorkspaceModel {
    // MARK: Listing and reading

    /// The versions kept beside a file. Edits in an open tab are saved first, so the
    /// current version is what the person sees in the editor.
    func conflictVersionListing(of path: VaultPath) async throws -> ConflictVersionListing {
        guard let root = folderAccess?.root else { throw GraphiteError.unavailable("No vault is open.") }
        // A note in conflict with another app's edit cannot be saved until that is settled,
        // and its versions are what settles it, so they are listed all the same.
        do { try await saveOpenDocument(at: path) } catch GraphiteError.conflict {}
        let location = try path.url(in: root)
        let conflictVersionStore = conflictVersions.store
        let listing = try await Task.detached(priority: .userInitiated) {
            // The stamp first: a change between the two reads then refuses a replacement.
            let currentStamp = FileChangeStamp.of(location)
            return ConflictVersionListing(versions: try conflictVersionStore.conflictVersions(of: location), currentStamp: currentStamp)
        }.value
        conflictVersions.mark(path, hasVersions: !listing.versions.isEmpty)
        return listing
    }

    /// Where a version's contents can be read; the provider downloads them when needed.
    func contentsLocation(of version: FileConflictVersion, ofFileAt path: VaultPath) async throws -> URL {
        guard let root = folderAccess?.root else { throw GraphiteError.unavailable("No vault is open.") }
        let location = try path.url(in: root)
        let conflictVersionStore = conflictVersions.store
        return try await Task.detached(priority: .userInitiated) { try conflictVersionStore.contentsLocation(ofVersion: version.id, ofFileAt: location) }.value
    }

    // MARK: Deciding

    /// Keeps the current file and removes `versions`, which the person chose to let go.
    func keepCurrentVersion(of path: VaultPath, removing versions: [FileConflictVersion]) async throws {
        guard let store, let root = folderAccess?.root else { throw GraphiteError.unavailable("No vault is open.") }
        let location = try path.url(in: root)
        let conflictVersionStore = conflictVersions.store, writer = store.writer
        let versionIdentifiers = versions.map(\.id)
        try await Task.detached(priority: .userInitiated) {
            try conflictVersionStore.removeVersions(versionIdentifiers, ofFileAt: location, using: writer)
        }.value
        await conflictVersions.checkNow(path)
    }

    /// Replaces the current file with `version`. The current contents are not kept, which
    /// the person confirmed; the other versions stay until they are decided about too.
    /// Throws `GraphiteError.conflict` when the file changed since `listing` was made.
    func replaceCurrentVersion(of path: VaultPath, with version: FileConflictVersion, listedIn listing: ConflictVersionListing) async throws {
        guard let store, let root = folderAccess?.root else { throw GraphiteError.unavailable("No vault is open.") }
        // Edits made since the listing are saved, which changes the file, so the
        // replacement is refused below and the person sees them compared first.
        var keptCopies: [VaultPath] = []
        do { try await saveOpenDocument(at: path) } catch GraphiteError.conflict {
            // The open text is in conflict with another app's edit and cannot be saved, and
            // these versions are what settles that. It goes to a copy, so choosing one loses
            // nothing, and that leaves the file as it was listed.
            keptCopies = try await copyEditsInConflict(at: path)
        }
        await copyCurrentVersionForRecovery(of: path)
        let location = try path.url(in: root)
        let conflictVersionStore = conflictVersions.store, writer = store.writer
        let replacedLocation = try await Task.detached(priority: .userInitiated) {
            try conflictVersionStore.replaceFile(at: location, withVersion: version.id, expecting: listing.currentStamp, using: writer)
        }.value
        await filesDidChangeByResolvingVersions([path] + keptCopies + [vaultPath(for: replacedLocation)].compactMap { replacedPath in replacedPath })
        await conflictVersions.checkNow(path)
        if let keptCopy = keptCopies.first { notice = "The text you had not saved in “\(path.name)” is kept in “\(keptCopy.name)”." }
    }

    /// Writes the unsaved edits of `path`'s open note or canvas beside it, which ends its
    /// conflict. A PDF's cannot be left behind that way, so the person is told what to do.
    private func copyEditsInConflict(at path: VaultPath) async throws -> [VaultPath] {
        var copies: [VaultPath] = []
        for document in tabDocuments.values where document.loadedPath == path {
            if let note = document.markdownSession, note.hasUnsavedChanges { copies.append(try await note.saveSeparateCopy()) }
            if let canvas = document.canvasSession, canvas.hasUnsavedChanges { copies.append(try await canvas.saveSeparateCopy()) }
            if document.pdfSession?.hasUnsavedChanges == true {
                throw SeparateCopyRefusal.pdfHasUnsavedEdits(fileName: path.name)
            }
        }
        return copies
    }

    /// Keeps the note's text in File recovery before a chosen version replaces it, whether or
    /// not the note is open.
    private func copyCurrentVersionForRecovery(of path: VaultPath) async {
        guard preferences.isEnabled(.fileRecovery), let fileRecovery, let store, DocumentKind(path: path) == .markdown,
              let snapshot = try? await store.read(path, maximumBytes: FileRecoveryStore.maximumSnapshotBytes), // Unreadable or too large: no copy to take.
              let text = String(data: snapshot.data, encoding: .utf8) else { return }
        // Best effort: the person confirmed replacing this version.
        _ = try? await Task.detached(priority: .utility) { try fileRecovery.takeSnapshot(of: text, for: path, minimumInterval: 0) }.value
    }

    /// Keeps `version` as a file of its own beside the current one, named as a conflict
    /// copy, and returns its path. The current file is untouched.
    func keepAsSeparateFile(_ version: FileConflictVersion, of path: VaultPath) async throws -> VaultPath {
        guard let store, let root = folderAccess?.root else { throw GraphiteError.unavailable("No vault is open.") }
        let stem = ConflictCopyName.stem(forVersionOf: path.stem, deviceName: version.deviceName, date: version.modified,
                                         isNote: DocumentKind(path: path) == .markdown)
        // The extension as the file spells it.
        let copyPath = try await store.uniquePath(directory: path.parent, stem: stem, extension: (path.name as NSString).pathExtension)
        let location = try path.url(in: root), copyLocation = try copyPath.url(in: root)
        let conflictVersionStore = conflictVersions.store, writer = store.writer
        try await Task.detached(priority: .userInitiated) {
            try conflictVersionStore.keepVersion(version.id, ofFileAt: location, asSeparateFileAt: copyLocation, using: writer)
        }.value
        await filesDidChangeByResolvingVersions([copyPath])
        await conflictVersions.checkNow(path)
        return copyPath
    }

    /// Graphite's own coordinated writes send no external-change notice, so the sidebar,
    /// the index, and open tabs of these files take the change here, through the path
    /// that handles a change made by another app.
    private func filesDidChangeByResolvingVersions(_ paths: [VaultPath]) async {
        await listings.listAgain()
        refreshIndex(for: paths)
        await checkOpenDocumentsForExternalChanges(limitedTo: Set(paths))
        // Images and embeds of the file show its new contents.
        drawingVersion += 1
    }

    private func saveOpenDocument(at path: VaultPath) async throws {
        for document in tabDocuments.values where document.loadedPath == path { try await document.save() }
        try await openNoteTakingChanges(at: path)?.save()
    }
}
