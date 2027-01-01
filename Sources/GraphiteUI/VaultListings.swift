/**
 * File: VaultListings.swift
 * -------------------------
 * Layer: UI
 * Description: What a window's file lists show of the open vault's folders, and which folders have to be listed again.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The root's sorted listing, and for every other folder a count its rows and the library list again for. A change to a named
/// file touches the folder it names and no other.
///
/// Listing a root of 24,712 files reads each file's metadata and sorts them, about 360,000 name comparisons; so a change to a
/// named file reads that one file and places it in the listing already sorted. The root is listed in full only when a vault
/// opens, when Graphite's own command may have moved anything, and when another app changed what cannot be named.
@MainActor @Observable
final class VaultListings {
    private(set) var rootEntries: [VaultEntry] = []
    /// False from the moment a vault opens until its root was first listed: an empty `rootEntries` then says nothing about
    /// the vault.
    private(set) var hasListedRoot = false
    /// Counts the changes known to each folder, which rows and the library showing it list again for.
    private(set) var folderVersions: [VaultPath: Int] = [:]
    /// Raised when every folder on screen has to list itself again.
    private(set) var everyFolderVersion = 0
    /// The files Graphite saved, and their folders' listings, in a vault sorted by modified time (`placeSavedFiles`).
    @ObservationIgnored var listingsAfterSaves = FolderListingsAfterSaves()
    /// Which root listing is the latest asked for: an older one finishing later is dropped.
    @ObservationIgnored private var rootListingNumber = 0
    @ObservationIgnored private var rootListingInFlight: Task<Void, Never>?
    /// The root folder's own date just before its last listing: it moves when a name is added or removed.
    @ObservationIgnored private var rootDateAtLastListing: Date?

    /// The open vault's files; another one from the moment another vault is open, which drops what was read for the last.
    @ObservationIgnored let store: () -> VaultStore?
    @ObservationIgnored private let sortOrder: () -> FileSortOrder
    /// Told of each full listing of the root that differs from what was shown; not of named items placed in it.
    @ObservationIgnored private let rootDidChange: ([VaultEntry]) -> Void
    @ObservationIgnored private let reportProblem: (any Error) -> Void

    init(store: @escaping () -> VaultStore?, sortOrder: @escaping () -> FileSortOrder, rootDidChange: @escaping ([VaultEntry]) -> Void,
         reportProblem: @escaping (any Error) -> Void) {
        self.store = store
        self.sortOrder = sortOrder
        self.rootDidChange = rootDidChange
        self.reportProblem = reportProblem
    }

    /// The vault is being left: nothing listed of it, nor a listing under way, shows in the next.
    func forgetVault() {
        rootEntries = []
        hasListedRoot = false
        folderVersions = [:]
        listingsAfterSaves.forgetAll()
        rootListingNumber += 1
        rootListingInFlight = nil
        rootDateAtLastListing = nil
    }

    // MARK: Every folder

    /// Lists the root, and has every expanded folder list itself: for a change of Graphite's own that may have moved anything.
    func listAgain() async {
        listingsAfterSaves.forgetAll()
        await listRoot()
        haveEveryFolderListItself()
    }

    func haveEveryFolderListItself() {
        everyFolderVersion += 1
    }

    /// The window was away: the root is listed again when its date says a name came or went, and whatever it says after a long
    /// absence, since a sort by date also reads the dates of files edited meanwhile. A vault still opening has its first
    /// listing under way.
    func listAgainAfterAbsence(wasLong: Bool) async {
        guard rootListingInFlight == nil else { return }
        if !wasLong, await isRootUnmoved() { return }
        await listAgain()
    }

    // MARK: The root

    /// Lists the root off the main actor and adopts the result when it differs. A listing asked for later wins, whichever
    /// ends first.
    func listRoot() async {
        guard let store = store() else { return }
        rootListingNumber += 1
        let listingNumber = rootListingNumber
        let listing = Task { await readRoot(from: store, listingNumber: listingNumber) }
        rootListingInFlight = listing
        await listing.value
        if listingNumber == rootListingNumber { rootListingInFlight = nil }
    }

    private func readRoot(from store: VaultStore, listingNumber: Int) async {
        let sortOrder = sortOrder()
        do {
            let rootDate = await store.listingDate(of: .root)
            let entries = try await store.children(of: .root, sortedBy: sortOrder)
            guard isLatestRootListing(listingNumber, of: store) else { return }
            adoptRoot(entries, listedAt: rootDate)
        } catch {
            guard isLatestRootListing(listingNumber, of: store) else { return }
            hasListedRoot = true
            reportProblem(error)
        }
        // The vault's settings arrived with another order while this one was being sorted.
        if isLatestRootListing(listingNumber, of: store), self.sortOrder() != sortOrder { await listRoot() }
    }

    private func isLatestRootListing(_ listingNumber: Int, of store: VaultStore) -> Bool {
        store === self.store() && listingNumber == rootListingNumber
    }

    /// - Parameter rootDate: The root folder's own date just before it was listed; nil when it could not be read.
    func adoptRoot(_ entries: [VaultEntry], listedAt rootDate: Date?) {
        rootDateAtLastListing = rootDate
        hasListedRoot = true
        // An unchanged listing asks the file provider about nothing again, and no row is drawn.
        guard entries != rootEntries else { return }
        rootEntries = entries
        rootDidChange(entries)
    }

    /// Whether the root's date says no name came or went since it was listed. False while it is being listed, and when it
    /// never was.
    func isRootUnmoved() async -> Bool {
        guard rootListingInFlight == nil, rootDateAtLastListing != nil, let store = store() else { return false }
        return await store.listingDate(of: .root) == rootDateAtLastListing
    }

    // MARK: Changes to named items

    /// Another app wrote files: one of them may be the newest of its folder now.
    func forgetSaves() {
        listingsAfterSaves.forgetAll()
    }

    /// Items were made or deleted at `paths`: the listings of the folders above them, which may be new as well, follow.
    func refreshFolders(above paths: [VaultPath]) async {
        guard !paths.isEmpty else { return }
        var foldersAbove: Set<VaultPath> = [.root]
        for path in paths {
            var folder = path.parent
            while !folder.rawValue.isEmpty, foldersAbove.insert(folder).inserted { folder = folder.parent }
        }
        await refresh(changedItems: paths, foldersToListAgain: foldersAbove)
    }

    /// Brings the listings up to date with changes to these items and leaves everything else alone: each top-level item they
    /// are in is read and placed in the root's sorted listing, and only `foldersToListAgain` list themselves; for
    /// `isAfterSaves` they place the files saved instead (`FolderListingsAfterSaves`).
    func refresh(changedItems: [VaultPath], foldersToListAgain: Set<VaultPath>, isAfterSaves: Bool = false) async {
        guard let store = store() else { return }
        if !isAfterSaves { listingsAfterSaves.forget(foldersToListAgain) }
        // Read after a listing under way, so it cannot bring back what changed since it read.
        await rootListingInFlight?.value
        guard store === self.store() else { return }
        let changes = await store.entries(at: Set(changedItems.compactMap(Self.topLevelItem)))
        guard store === self.store() else { return }
        await placeInRoot(changes, of: store)
        guard store === self.store(), !foldersToListAgain.isEmpty else { return }
        var versions = folderVersions
        for folder in foldersToListAgain { versions[folder, default: 0] += 1 }
        folderVersions = versions
    }

    /// The item directly in the vault's root that holds `path`, or is it.
    nonisolated static func topLevelItem(of path: VaultPath) -> VaultPath? {
        guard let firstComponent = path.rawValue.split(separator: "/", maxSplits: 1).first else { return nil }
        return try? VaultPath(String(firstComponent)) // A name no vault path can hold is not listed.
    }

    /// Takes the comparisons off the main actor, where a sync's many reports would add up. The root's listing may change
    /// meanwhile, and the changes are then placed in the new one; the changes of a vault left meanwhile are dropped, or its
    /// files would show in the listing of the next.
    func placeInRoot(_ changes: [VaultPath: VaultEntry?], of store: VaultStore) async {
        let sortOrder = sortOrder()
        while store === self.store() {
            let listedEntries = rootEntries
            let placedEntries = await Task.detached(priority: .utility) { () -> [VaultEntry] in
                // A folder's listed date moves with each file added to it, and no list draws it:
                // a folder already listed stays as it is, and so do the root's rows. Folders
                // come first in every order.
                let listedFolders = Set(listedEntries.prefix { entry in entry.isDirectory }.map(\.path))
                let shownChanges = changes.filter { path, entry in entry?.isDirectory != true || !listedFolders.contains(path) }
                return sortOrder.applying(shownChanges, to: listedEntries)
            }.value
            guard store === self.store(), listedEntries == rootEntries else { continue }
            if placedEntries != listedEntries { rootEntries = placedEntries }
            return
        }
    }

    /// Graphite wrote these files: in a vault sorted by modified time they change places, as in Obsidian. The next saves of
    /// the file saved last in its folder, one every few seconds of writing, move nothing and list nothing.
    func placeSavedFiles(_ paths: [VaultPath]) {
        let sortOrder = sortOrder()
        guard sortOrder == .byModifiedTime || sortOrder == .byModifiedTimeReverse else {
            listingsAfterSaves.forgetAll()
            return
        }
        let movedPaths = paths.filter { path in !path.isHidden && listingsAfterSaves.lastSavedFiles[path.parent] != path }
        guard !movedPaths.isEmpty else { return }
        for path in movedPaths { listingsAfterSaves.recordSave(of: path) }
        Task { await refresh(changedItems: movedPaths, foldersToListAgain: Set(movedPaths.map(\.parent)), isAfterSaves: true) }
    }
}
