/**
 * File: WorkspaceFileBatch.swift
 * ------------------------------
 * Layer: UI
 * Description: Moving and deleting several files at once, as the sidebar's Select picks them: each item goes through the
 *              same move or deletion as one item, and the bar offers one Undo for all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Moves each item into `folder`, keeping its name, and offers one Undo for the whole move. Each item is planned and
    /// answered as a move of its own is (`move(_:to:)`): the question "Update links?" is asked in turn, and an item that
    /// cannot move (its folder already holds the name) is reported while the others still move.
    func move(_ paths: [VaultPath], into folder: VaultPath) async {
        await fileUndo.offerOneUndo { [self] in
            var movesWaitingForAnswer: Set<VaultPath> = []
            for path in paths where !folder.isInside(path) && folder != path.parent {
                do {
                    let outcome = await move(path, to: try folder.appending(path.name))
                    if outcome == .awaitingAnswer || outcome == .queued { movesWaitingForAnswer.insert(path) }
                } catch {
                    errorMessage.report(error)
                }
            }
            return movesWaitingForAnswer
        }
    }

    /// Deletes each item as `delete(_:)` deletes one, without asking (the caller asked, or the policy did not need to), and
    /// offers one Undo that puts all of them back.
    func delete(_ paths: [VaultPath]) async {
        await fileUndo.offerOneUndo { [self] in
            for path in paths { await delete(path) }
            return []
        }
    }
}
