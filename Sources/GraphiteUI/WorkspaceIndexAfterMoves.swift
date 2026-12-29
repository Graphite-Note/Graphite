/**
 * File: WorkspaceIndexAfterMoves.swift
 * ------------------------------------
 * Layer: UI
 * Description: The index after Graphite's own moves, copies and deletions: the rows of the files are read again, and the
 *              open notes that show one of the files are drawn again.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Refreshes the index rows of moved files, with the next move waiting for it. A scan would
    /// leave no way to wait short of the whole vault, and it reads these same files.
    func refreshIndexFollowingMove(_ paths: [VaultPath]) {
        guard let index, let root = folderAccess?.root else { return }
        let uniquePaths = Array(Set(paths))
        let previousRefresh = vaultChangesInTurn.indexRefreshFollowingMoves
        vaultChangesInTurn.indexRefreshFollowingMoves = Task(priority: .userInitiated) { [weak self] in
            await previousRefresh?.value
            do {
                try await index.refresh(paths: uniquePaths, root: root)
            } catch {
                if let self, self.index === index { indexScan.needAttention() } // Else the vault was left meanwhile.
            }
            // Everything is read again for the move, so the next save has none of it left to report.
            let factsVersion = await index.refreshedFactsVersion
            if let self, self.index === index { shownIndexFactsVersion = shownIndexFactsVersion.merged(with: factsVersion) }
            self?.recordIndexChange(paths: nil)
        }
    }

    /// Refreshes the index rows of changed files; beyond a few hundred, one scan is cheaper.
    /// A scan already running may have passed these files, and starting another does
    /// nothing until it ends, so the rows are then refreshed one by one instead.
    func refreshIndexAfterFileChanges(_ paths: [VaultPath]) {
        let uniquePaths = Array(Set(paths))
        guard uniquePaths.count <= Self.maximumIncrementalRefreshCount || indexScan.isRunning else {
            scanFollowUp.isRefreshWaiting = true // Open notes that show one of the files are drawn again once it is found gone.
            startIndexing()
            return
        }
        listings.placeSavedFiles(uniquePaths)
        Task(priority: .utility) { [store] in
            await refreshIndexAndRecordChange(for: uniquePaths)
            // An open note went on showing a picture that was deleted.
            guard self.store === store else { return }
            await redrawWhatTheChangesShow(uniquePaths)
        }
    }

    /// An embed whose text stays the same (`![[Slides.pdf]]`, with the PDF now in another folder) goes on showing its file
    /// at the old place, where a tap opens nothing and a highlight cannot be saved. The iPad and the iPhone are not told of
    /// Graphite's own moves as they are of another app's, so the embeds look their files up again here, once the index
    /// knows the new places.
    func redrawEmbedsOfMovedFiles(_ files: [VaultPath], in store: VaultStore) {
        let indexRefresh = vaultChangesInTurn.indexRefreshFollowingMoves
        Task {
            await indexRefresh?.value
            guard self.store === store else { return }
            if files.count > Self.maximumIncrementalRefreshCount { drawingVersion += 1 } else { await redrawWhatTheChangesShow(files) }
        }
    }
}
