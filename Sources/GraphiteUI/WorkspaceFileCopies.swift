/**
 * File: WorkspaceFileCopies.swift
 * -------------------------------
 * Layer: UI
 * Description: File explorer actions: Make a Copy of one item, which opens, and of several, which do not.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    func duplicate(_ path: VaultPath) async {
        guard let store else { return }
        do {
            try await saveOpenDocuments(beforeChanging: [path])
            try await saveEditsInEveryWindow(of: [path])
            guard store === self.store else { return } // Another vault opened meanwhile, where the path is another item's.
            let filesInFolder = isDirectory(path) ? (try await index?.paths(inside: path) ?? []) : []
            let copy = try await workUnderWay.copies.including { try await store.duplicate(path) }
            guard store === self.store else { return }
            // A copied folder's files are indexed one by one; the folder itself has no row.
            let copiedFiles = filesInFolder.isEmpty ? [copy] : filesInFolder.compactMap { file in try? file.replacingPrefix(path, with: copy) }
            refreshIndexAfterFileChanges(copiedFiles)
            if !isDirectory(copy) { await open(copy) }
            await showInListings(copy)
        } catch { errorMessage.report(error) }
    }

    /// Makes a copy of each item beside it, as Make a Copy does for one, without opening any of
    /// the copies. An item whose copy fails is named in the message; the others are still copied.
    func duplicate(_ paths: [VaultPath]) async {
        guard let store, !paths.isEmpty else { return }
        do {
            try await saveOpenDocuments(beforeChanging: paths)
            try await saveEditsInEveryWindow(of: paths)
        } catch {
            errorMessage.report(error)
            return
        }
        guard store === self.store else { return } // Another vault opened meanwhile, where the paths are other items'.
        var copiedFiles: [VaultPath] = []
        var failedNames: [String] = [], failureReason: String?
        let folders = Set(paths.filter(isDirectory)), index = index
        var locationsOfCopies: [URL] = []
        for path in paths {
            do {
                let filesInFolder = folders.contains(path) ? (try await index?.paths(inside: path) ?? []) : []
                let copy = try await workUnderWay.copies.including { try await store.duplicate(path, flushesDriveCache: false) }
                locationsOfCopies.append(try copy.url(in: store.root))
                // A copied file's path is always valid.
                let copiedInside = filesInFolder.compactMap { file in try? file.replacingPrefix(path, with: copy) } // Not valid: not indexed here.
                copiedFiles += filesInFolder.isEmpty ? [copy] : copiedInside
            } catch {
                failedNames.append("“\(path.name)”")
                failureReason = failureReason ?? WriteFailure.reason(of: error)
            }
        }
        // Once for all of them, before anything shows them: after each file it was most of a small one's time.
        await workUnderWay.copies.including {
            await Task.detached { [locationsOfCopies] in AtomicFileWriter.flushToPermanentStorage(foldersOf: locationsOfCopies) }.value
        }
        if store === self.store {
            refreshIndexAfterFileChanges(copiedFiles)
            await listings.listAgain()
        }
        if !failedNames.isEmpty { errorMessage = "Could not make a copy of " + failedNames.joined(separator: ", ") + "." + (failureReason.map { reason in " " + reason } ?? "") }
    }
}
