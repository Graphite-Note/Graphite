/**
 * File: CommunityPluginHostRenaming.swift
 * ---------------------------------------
 * Layer: UI
 * Description: A community plugin's rename or move of a file, which updates the links to it as the vault's setting
 *              says and answers the plugin once the move is over.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.4
 * Date: 29/12/2026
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
        switch await workspace.moveAndAwaitAnswer(source, to: destination, answerDeadline: renameAnswerDeadline) {
        case .moved:
            return ["stat": NSNull()] as [String: Any]
        case .refused(let refusal):
            return Self.failure(Self.failureKind(of: refusal), refusal.message)
        case .awaitingAnswer, .queued:
            return Self.failure("cancelled", FileMoveRefusal.cancelled(movedName: source.name).message)
        }
    }

    private static func failureKind(of refusal: FileMoveRefusal) -> String {
        switch refusal {
        case .destinationTaken: "alreadyExists"
        case .cancelled: "cancelled"
        case .noVaultOpen, .alreadyMoving, .vaultStillBeingRead, .vaultClosed, .itemDeleted, .nameBreaksWikilinks, .failed: "unavailable"
        }
    }
}
