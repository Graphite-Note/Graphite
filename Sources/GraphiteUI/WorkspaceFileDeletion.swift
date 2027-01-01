/**
 * File: WorkspaceFileDeletion.swift
 * ---------------------------------
 * Layer: UI
 * Description: Deletes a file or folder, and takes it out of every window that shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Deletes an item as the vault's settings say, and offers to take that back where it can be.
    func delete(_ path: VaultPath) async {
        if await deleteBeforeListing(path) { await showInListings(path) }
    }

    /// Deletes an item, which the file lists show until they are told (`showInListings`), as after several of them.
    /// - Returns: Whether the item is gone from the vault still open.
    func deleteBeforeListing(_ path: VaultPath) async -> Bool {
        guard let store else { return false }
        // Read now: a vault opened before the file goes has a setting of its own, which can be to delete for good.
        let deletionMethod = vaultSettings.deletionMethod
        do {
            // Edits still waiting for autosave are saved first: the copy in the trash is then
            // complete, and a deletion that fails loses nothing. The tabs close only once the
            // deletion succeeds (`closeTabsOfDeletedItem`); a save attempted after that finds the
            // file gone and fails rather than bringing it back.
            try await saveEditsInEveryWindow(of: [path])
            guard self.store === store else { return false } // Another vault was opened meanwhile, where the path is another item's.
            let removedFiles = isDirectory(path) ? (try await index?.paths(inside: path) ?? []) : [path]
            // Copies first, with any unsaved edits: the vault's settings may delete permanently.
            let notesWithoutCopy = await snapshotBeforeDeleting(removedFiles)
            let changesInTurn = vaultChangesInTurn // Another vault may open during the deletion.
            let (outcome, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: deletionMethod)
            changesInTurn.itemDeleted(path)
            closeTabsInOtherWindows(ofItemDeletedAt: path, in: store)
            guard self.store === store else { return false } // As above: the other vault's note of this name keeps its tab and its draft.
            fileTreeNaming?.itemLeftItsFolder(path)
            offerUndoOfDeletion(of: path, removedFiles: removedFiles, outcome: outcome, trashedLocation: trashedLocation)
            await takeDeletedItemOutOfWindow(path, removedFiles: removedFiles)
            guard self.store === store else { return false }
            tellAboutDeletion(of: path, outcome: outcome, method: deletionMethod, notesWithoutCopy: notesWithoutCopy)
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    private func closeTabsInOtherWindows(ofItemDeletedAt path: VaultPath, in store: VaultStore) {
        guard let location = try? path.url(in: store.root) else { return } // A path in the vault, just deleted there.
        for window in processServices.openWindows.all where window !== openWindow { window.closeTabsOfDeletedItem(location) }
    }

    /// The deleted item leaves this window's open folders, tabs, index and drafts.
    private func takeDeletedItemOutOfWindow(_ path: VaultPath, removedFiles: [VaultPath]) async {
        expandedFolders = expandedFolders.filter { folder in !folder.isInside(path) }
        closeTabsOfDeletedItem(at: path)
        refreshIndexAfterFileChanges(removedFiles)
        // Last what can suspend, as another vault may open then too.
        await forgetDrafts(inside: path)
    }

    /// Says where the item went when that is not where the settings say, and how many notes File recovery has no copy of.
    private func tellAboutDeletion(of path: VaultPath, outcome: DeletionOutcome, method: DeletionMethod, notesWithoutCopy: Int) {
        if case .movedToVaultTrash = outcome, method == .systemTrash {
            notice = "This storage has no system trash, so “\(path.name)” was moved to the vault's .trash folder instead."
        }
        if notesWithoutCopy > 0 {
            notice = "File recovery kept copies of \(Self.maximumNotesCopiedBeforeDeletion) of the notes in “\(path.name)”, the most it copies at once; "
                + "\(notesWithoutCopy.formatted()) more have none."
        }
    }

    /// Closes this window's tabs of an item another window has deleted, as that window closes its own.
    func closeTabsOfItemDeletedInAnotherWindow(at location: URL) {
        guard let path = vaultPath(for: location) else { return } // It is of another vault.
        closeTabsOfDeletedItem(at: path)
        // Moved there right before: this window heard of the move when the item was gone again, and kept its tabs where they were.
        for oldPath in outsideMoves.rememberDeletion(of: path) where isNothingThere(at: oldPath) { closeTabsOfDeletedItem(at: oldPath) }
    }

    /// Closes the window's tabs of a deleted item: such a tab showed a note that is in no file any more, and asked about
    /// another version as soon as something was typed in it. A tab with something typed since the deletion saved it, which
    /// in a cloud folder can take seconds, stays, and asks.
    func closeTabsOfDeletedItem(at path: VaultPath) {
        let hasUnsavedChanges = tabDocuments.values.contains { document in document.loadedPath?.isInside(path) == true && document.hasUnsavedChanges }
        if !hasUnsavedChanges { forgetInNavigation(path) }
    }

    /// An item another window deleted right after moving it has no tab at its new place, where this one took it: the deletion
    /// was told before the move had been followed.
    func closeTabsOfItemsDeletedAfterMove(to newPath: VaultPath) {
        for path in outsideMoves.deletionsLately(touching: newPath) where isNothingThere(at: path) { closeTabsOfDeletedItem(at: path) }
    }

    private func isNothingThere(at path: VaultPath) -> Bool {
        guard let store, let location = try? path.url(in: store.root) else { return false } // Not looked at: its tabs stay.
        return !FileManager.default.fileExists(atPath: location.path)
    }
}
