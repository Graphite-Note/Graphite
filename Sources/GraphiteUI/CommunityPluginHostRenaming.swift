/**
 * File: CommunityPluginHostRenaming.swift
 * ---------------------------------------
 * Layer: UI
 * Description: A community plugin's rename or move of a file, which updates the links to it as the vault's setting
 *              says and answers the plugin once the move is over.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

extension CommunityPluginHost {
    /// Obsidian's `fileManager.renameFile`: the move rewrites links as the vault's setting
    /// says, asking first when "Automatically update internal links" is off. The plugin is
    /// answered from what the move came to, never from the files on disk.
    func renameFileUpdatingLinks(_ message: [String: Any]) async -> Any {
        guard let workspace, let source = (message["path"] as? String).flatMap({ path in try? VaultPath(path) }),
              let destination = (message["destinationPath"] as? String).flatMap({ path in try? VaultPath(path) }) else {
            return Self.failure("invalidPath", "The plugin named no file to rename.")
        }
        workspace.answeredMoveOutcomes[source] = nil
        var outcome = await workspace.move(source, to: destination)
        if outcome == .awaitingAnswer || outcome == .queued { outcome = await outcomeOfMoveWaitingForAnswer(of: source, in: workspace) }
        switch outcome {
        case .moved:
            return ["stat": NSNull()] as [String: Any]
        case .refused(let refusal):
            return Self.failure(Self.failureKind(of: refusal), refusal.message)
        case .awaitingAnswer, .queued:
            return Self.failure("cancelled", FileMoveRefusal.cancelled(movedName: source.name).message)
        }
    }

    /// The person may be asked whether to update links, or the move may wait behind another;
    /// the plugin waits for the answer and for the whole move it starts, however long it runs.
    /// Only time in which the file is neither asked about nor moving counts toward the deadline.
    private func outcomeOfMoveWaitingForAnswer(of source: VaultPath, in workspace: WorkspaceModel) async -> FileMoveOutcome {
        // Set when the file is first seen neither asked about nor moving; nil while it is.
        var deadline: ContinuousClock.Instant?
        while workspace.answeredMoveOutcomes[source] == nil {
            let pendingMove = workspace.pendingMove
            let isAskedAbout = pendingMove?.path == source
                || pendingMove?.queuedMoves.requests.contains(where: { request in request.askedPath == source }) == true
            let now = ContinuousClock.now
            if isAskedAbout || workspace.pathsMovingAfterAnswer.contains(source) {
                deadline = nil
            } else if let deadline {
                if now >= deadline { break }
            } else {
                deadline = now + renameAnswerDeadline
            }
            try? await Task.sleep(for: .milliseconds(100)) // Cancellation only shortens the pause; the outcome and the deadline end the wait.
        }
        return workspace.answeredMoveOutcomes.removeValue(forKey: source) ?? .refused(.cancelled(movedName: source.name))
    }

    private static func failureKind(of refusal: FileMoveRefusal) -> String {
        switch refusal {
        case .destinationTaken: "alreadyExists"
        case .cancelled: "cancelled"
        case .noVaultOpen, .alreadyMoving, .vaultStillBeingRead, .vaultClosed, .itemDeleted, .nameBreaksWikilinks, .failed: "unavailable"
        }
    }
}
