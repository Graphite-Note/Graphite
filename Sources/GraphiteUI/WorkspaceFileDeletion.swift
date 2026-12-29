/**
 * File: WorkspaceFileDeletion.swift
 * ---------------------------------
 * Layer: UI
 * Description: Deletes a file or folder, and takes it out of every window that shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Deletes an item as the vault's settings say, and offers to take that back where it can be.
    func delete(_ path: VaultPath) async {
        guard let store else { return }
        // Read now: a vault opened before the file goes has a setting of its own, which can be to delete for good.
        let deletionMethod = vaultSettings.deletionMethod
        do {
            // Edits still waiting for autosave are saved first: the copy in the trash is then
            // complete, and a deletion that fails loses nothing. The tabs close only once the
            // deletion succeeds (`closeTabsOfDeletedItem`); a save attempted after that finds the
            // file gone and fails rather than bringing it back.
            try await saveEditsInEveryWindow(of: [path])
            guard self.store === store else { return } // Another vault was opened meanwhile, where the path is another item's.
            let removedFiles = isDirectory(path) ? (try await index?.paths(inside: path) ?? []) : [path]
            // Copies first, with any unsaved edits: the vault's settings may delete permanently.
            let notesWithoutCopy = await snapshotBeforeDeleting(removedFiles)
            let changesInTurn = vaultChangesInTurn // Another vault may open during the deletion.
            let (outcome, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: deletionMethod)
            changesInTurn.itemDeleted(path)
            closeTabsInOtherWindows(ofItemDeletedAt: path, in: store)
            guard self.store === store else { return } // As above: the other vault's note of this name keeps its tab and its draft.
            fileTreeNaming?.itemLeftItsFolder(path)
            offerUndoOfDeletion(of: path, removedFiles: removedFiles, outcome: outcome, trashedLocation: trashedLocation)
            await takeDeletedItemOutOfWindow(path, removedFiles: removedFiles)
            guard self.store === store else { return }
            await showInListings(path)
            tellAboutDeletion(of: path, outcome: outcome, method: deletionMethod, notesWithoutCopy: notesWithoutCopy)
        } catch { errorMessage.report(error) }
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
        if let path = vaultPath(for: location) { closeTabsOfDeletedItem(at: path) } // Else it is of another vault.
    }

    /// Closes the window's tabs of a deleted item: such a tab showed a note that is in no file any more, and asked about
    /// another version as soon as something was typed in it. A tab with something typed since the deletion saved it, which
    /// in a cloud folder can take seconds, stays, and asks.
    private func closeTabsOfDeletedItem(at path: VaultPath) {
        let hasUnsavedChanges = tabDocuments.values.contains { document in document.loadedPath?.isInside(path) == true && document.hasUnsavedChanges }
        if !hasUnsavedChanges { forgetInNavigation(path) }
    }
}
