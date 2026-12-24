/**
 * File: FileMoveOutcome.swift
 * ---------------------------
 * Layer: UI
 * Description: What a move or rename asked for came to, and why one was not made.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore

/// What a request to move or rename an item came to.
enum FileMoveOutcome: Equatable {
    /// The item is at its new place.
    case moved
    case refused(FileMoveRefusal)
    /// The person is asked whether to update links; the answer completes the move.
    case awaitingAnswer
    /// Another move's question is open; this move runs once it is answered.
    case queued
}

/// Why a move did not happen.
enum FileMoveRefusal: Equatable {
    case noVaultOpen
    case alreadyMoving
    case destinationTaken(VaultPath)
    case vaultStillBeingRead(movedName: String)
    /// Another vault opened in the window before the item moved.
    case vaultClosed(movedName: String)
    /// The item went before its turn to move came. What has its path by then is another item.
    case itemDeleted(movedName: String)
    /// The person dismissed the "Update links?" question without answering it.
    case cancelled(movedName: String)
    /// Notes name the item in Wikilinks, which cannot hold `newName`.
    case nameBreaksWikilinks(newName: String, movedName: String)
    case failed(message: String)

    var message: String {
        switch self {
        case .noVaultOpen: "No vault is open."
        case .alreadyMoving: "The item is already being moved."
        case .destinationTaken(let destination): "“\(destination.rawValue)” already exists."
        case .vaultStillBeingRead(let movedName): "Graphite is still reading the vault, so the links to “\(movedName)” cannot be updated yet. Try again when reading has finished."
        case .vaultClosed(let movedName): "“\(movedName)” was not moved, because its vault is no longer open here."
        case .itemDeleted(let movedName): "“\(movedName)” was deleted before it could be moved, so nothing was moved."
        case .cancelled(let movedName): "“\(movedName)” was not renamed."
        case .nameBreaksWikilinks(let newName, let movedName):
            "“\(newName)” cannot be used, because notes link to “\(movedName)” with Wikilinks, and a Wikilink cannot hold # ^ [ ] or |. Nothing was moved."
        case .failed(let message): message
        }
    }
}
