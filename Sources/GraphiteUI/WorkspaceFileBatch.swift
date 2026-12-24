/**
 * File: WorkspaceFileBatch.swift
 * ------------------------------
 * Layer: UI
 * Description: Moving and deleting several files at once, as the sidebar's Select and the Mac file tree's chosen rows pick
 *              them: each item goes through the same move or deletion as one item, and the bar offers one Undo for all of
 *              them. Deleting several asks once, where deleting one would ask.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Moves each item into `folder`, keeping its name, and offers one Undo for the whole move. Each item is planned and
    /// answered as a move of its own is (`move(_:to:)`): the question "Update links?" is asked in turn, and an item that
    /// cannot move (its folder already holds the name) is reported while the others still move.
    func move(_ paths: [VaultPath], into folder: VaultPath) async {
        // Of all of them, so that quitting between two does not leave the rest where they were.
        await vaultChangesAskedFor.including { await moveOneAfterAnother(paths, into: folder) }
    }

    private func moveOneAfterAnother(_ paths: [VaultPath], into folder: VaultPath) async {
        // All asked for now: the folder, or one around an item, may be renamed before the last item's turn.
        let requests = Dictionary(paths.map { path in
            (path, Result { vaultChangesInTurn.request(path, to: try folder.appending(path.name)) })
        }) { first, _ in first }
        await fileUndo.offerOneUndo { [self] in
            var movesWaitingForAnswer: Set<VaultPath> = []
            await reportingEveryProblem(ofEach: paths.filter { path in !folder.isInside(path) && folder != path.parent }) { path in
                do {
                    guard let request = try requests[path]?.get() else { return }
                    let outcome = await planMove(request, asking: nil)
                    if outcome == .awaitingAnswer || outcome == .queued { movesWaitingForAnswer.insert(path) }
                } catch {
                    errorMessage.report(error)
                }
            }
            return movesWaitingForAnswer
        }
    }

    /// Makes a folder named `name` in `directory` and moves the items into it, as Move to…'s New Folder does: one step
    /// for "file these into a folder that does not exist yet". The Undo puts the items back and leaves the folder.
    func move(_ paths: [VaultPath], intoNewFolderNamed name: String, in directory: VaultPath) async {
        guard let store else { return }
        do {
            let folder = try await store.createFolder(named: name.trimmingCharacters(in: .whitespaces), in: directory)
            await refreshDirectory()
            recordMoveDestination(folder)
            await move(paths, into: folder)
        } catch {
            errorMessage.report(error)
        }
    }

    /// Deletes several items at once, or asks once first, as `requestDeletion(of:undoIsVisible:)` does for one. An item
    /// inside a chosen folder goes with its folder.
    func requestDeletion(of paths: [VaultPath], undoIsVisible: Bool) async {
        let outermostPaths = Self.outermost(paths)
        if outermostPaths.count == 1 { return await requestDeletion(of: outermostPaths[0], undoIsVisible: undoIsVisible) }
        if deletionAsksFirst(undoIsVisible: undoIsVisible) { pendingDeletionOfItems = outermostPaths } else { await delete(outermostPaths) }
    }

    /// The paths not inside another of them: a folder chosen with items inside it moves, copies or deletes them with it.
    static func outermost(_ paths: [VaultPath]) -> [VaultPath] {
        paths.filter { path in !paths.contains { other in other != path && path.isInside(other) } }
    }

    /// Deletes each item as `delete(_:)` deletes one, without asking (the caller asked, or the policy did not need to), and
    /// offers one Undo that puts all of them back.
    func delete(_ paths: [VaultPath]) async {
        await fileUndo.offerOneUndo { [self] in
            await reportingEveryProblem(ofEach: paths) { path in await delete(path) }
            return []
        }
    }

    /// The items named in one message; a big selection can fail for many more.
    private static let maximumProblemsReported = 10

    /// Does `work` for each item. The message about one that failed would replace the message about the one before it, so
    /// they are shown together at the end.
    private func reportingEveryProblem(ofEach paths: [VaultPath], _ work: (VaultPath) async -> Void) async {
        var latestMessage = errorMessage
        var messages: [String] = []
        let vaultOfItems = store
        for path in paths {
            guard store === vaultOfItems else { break } // Another vault was opened meanwhile, where the paths are other items'.
            await work(path)
            guard let message = errorMessage, message != latestMessage else { continue }
            latestMessage = message
            messages.append(message)
        }
        guard messages.count > 1 else { return }
        let messagesLeftOut = messages.count - Self.maximumProblemsReported
        errorMessage = messages.prefix(Self.maximumProblemsReported).joined(separator: "\n\n") + (messagesLeftOut > 0 ? "\n\nAnd \(messagesLeftOut) more." : "")
    }
}
