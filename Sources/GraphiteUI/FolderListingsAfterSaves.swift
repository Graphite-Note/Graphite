/**
 * File: FolderListingsAfterSaves.swift
 * ------------------------------------
 * Layer: UI
 * Description: In a vault sorted by modified time, the listings of the folders Graphite saves files in, kept so that a
 *              save moves its file in the listing it has and the folder is not read again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import GraphiteCore

/// The last listing of each folder a file was saved in, and the files saved there since. Two notes of one folder written
/// in turns change places at each turn, and the folder, with thousands of files perhaps, was read and sorted each time.
struct FolderListingsAfterSaves {
    private struct Listing {
        let entries: [VaultEntry]
        let sortOrder: FileSortOrder
        /// How many saves were recorded as it was begun: it may lack the later ones.
        let saveCount: Int
    }

    /// A listing begun, which is kept once it is done if nothing but saves happened meanwhile.
    fileprivate struct BegunListing {
        let saveCount: Int
        let changeCount: Int
        /// The listing kept and the files saved since it was begun; nil when the folder has to be read.
        let kept: (entries: [VaultEntry], savedFiles: Set<VaultPath>)?
    }

    /// The file saved last in each folder: its next saves move nothing.
    private(set) var lastSavedFiles: [VaultPath: VaultPath] = [:]
    private var listings: [VaultPath: Listing] = [:]
    /// The files saved in each folder that its listing may lack, each with the number of its last save.
    private var savedFiles: [VaultPath: [VaultPath: Int]] = [:]
    private var saveCount = 0
    /// Raised when a listing is forgotten: one begun before that is not kept.
    private var changeCount = 0

    mutating func recordSave(of file: VaultPath) {
        saveCount += 1
        lastSavedFiles[file.parent] = file
        savedFiles[file.parent, default: [:]][file] = saveCount
    }

    /// Anything but a save changed what these folders hold: they are read again, and the file saved last there may no
    /// longer be the newest.
    mutating func forget(_ folders: Set<VaultPath>) {
        changeCount += 1
        for folder in folders {
            lastSavedFiles[folder] = nil
            listings[folder] = nil
            savedFiles[folder] = nil
        }
    }

    mutating func forgetAll() {
        changeCount += 1
        lastSavedFiles = [:]
        listings = [:]
        savedFiles = [:]
    }

    /// A folder asked for again without another save is read.
    fileprivate func beginListing(_ folder: VaultPath, sortOrder: FileSortOrder) -> BegunListing {
        var kept: (entries: [VaultEntry], savedFiles: Set<VaultPath>)?
        if let listing = listings[folder], listing.sortOrder == sortOrder {
            let filesSavedSince = (savedFiles[folder] ?? [:]).filter { _, saveNumber in saveNumber > listing.saveCount }
            if !filesSavedSince.isEmpty { kept = (listing.entries, Set(filesSavedSince.keys)) }
        }
        return BegunListing(saveCount: saveCount, changeCount: changeCount, kept: kept)
    }

    /// Kept only for a folder saves move files in, and not in the place of a listing begun later.
    fileprivate mutating func keep(_ entries: [VaultEntry], of folder: VaultPath, sortOrder: FileSortOrder, begun: BegunListing) {
        guard begun.changeCount == changeCount, lastSavedFiles[folder] != nil, begun.saveCount >= listings[folder]?.saveCount ?? 0 else { return }
        listings[folder] = Listing(entries: entries, sortOrder: sortOrder, saveCount: begun.saveCount)
        savedFiles[folder] = savedFiles[folder]?.filter { _, saveNumber in saveNumber > begun.saveCount }
    }
}

extension WorkspaceModel {
    /// What the file list shows in `folder`, in its order, worked out off the main actor.
    func childrenForFileList(of folder: VaultPath, in store: VaultStore, sortedBy sortOrder: FileSortOrder) async throws -> [VaultEntry] {
        let begun = folderListingsAfterSaves.beginListing(folder, sortOrder: sortOrder)
        let entries: [VaultEntry]
        if let kept = begun.kept {
            entries = await Self.placing(kept.savedFiles, in: kept.entries, of: store, sortedBy: sortOrder)
        } else {
            entries = try await store.children(of: folder, sortedBy: sortOrder)
        }
        if store === self.store { folderListingsAfterSaves.keep(entries, of: folder, sortOrder: sortOrder, begun: begun) }
        // The list asked again meanwhile: what it was given then is newer.
        try Task.checkCancellation()
        return entries
    }

    @concurrent private nonisolated static func placing(_ files: Set<VaultPath>, in entries: [VaultEntry], of store: VaultStore,
                                                        sortedBy sortOrder: FileSortOrder) async -> [VaultEntry] {
        sortOrder.applying(await store.entries(at: files), to: entries)
    }
}
