/**
 * File: WorkspaceMovesUnderWay.swift
 * ----------------------------------
 * Layer: UI
 * Description: Moves and renames, counted while they run, so that quitting and closing the window wait until every note
 *              they change is written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Plans the link updates; asks first unless "Automatically update internal links" is on.
    /// - Parameter ask: Asks the question in a sheet that covers the window, whose own question would stay behind it.
    @discardableResult
    func move(_ path: VaultPath, to destination: VaultPath, asking ask: ((PendingMove) -> Void)? = nil) async -> FileMoveOutcome {
        await vaultChangesAskedFor.including { await planMove(path, to: destination, asking: ask) }
    }

    /// The person's answer to "Update links?". The move is passed in: the dialog clears
    /// `pendingMove` as it closes, before its button's action runs. Dismissing the question
    /// without an answer cancels the moves queued behind it too.
    /// - Parameter ask: Asks the questions of the queued moves in a sheet that covers the window, as in `move(_:to:asking:)`.
    func resolve(_ pendingMove: PendingMove, updatesLinks: Bool, alwaysUpdates: Bool = false, asking ask: ((PendingMove) -> Void)? = nil) async {
        // From the answer on, with the moves queued behind it: what is saved first can take a while.
        await vaultChangesAskedFor.including {
            await carryOutAnswer(to: pendingMove, updatesLinks: updatesLinks, alwaysUpdates: alwaysUpdates, asking: ask)
        }
    }

    /// Runs the part of a move or a rename that changes files one after another, such as an item and then the notes linking to it.
    func changingSeveralFiles<Outcome>(_ changeFiles: @MainActor () async -> Outcome) async -> Outcome {
        // The window may open another vault before the last of those files is written, which ends its own hold on this folder.
        let accessToChangedFiles = folderAccess
        defer { withExtendedLifetime(accessToChangedFiles) {} }
        return await vaultChangesAskedFor.including { await vaultChangesUnderWay.including(changeFiles) }
    }
}
