/**
 * File: WorkspaceMovesUnderWay.swift
 * ----------------------------------
 * Layer: UI
 * Description: Moves and renames, counted while they run, so that quitting and closing the window wait until every note
 *              they change is written, and the moves that wait behind another's question.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// Shared by every copy of a `PendingMove`: the dialog answers with the copy it was
/// shown with, which may predate the moves queued behind it.
final class QueuedMoves {
    private(set) var requests: [RequestedMove] = []

    func append(_ request: RequestedMove) {
        let isThere = requests.contains { queued in queued.askedPath == request.askedPath && queued.askedDestination == request.askedDestination }
        if !isThere { requests.append(request) }
    }

    func removeAll() -> [RequestedMove] {
        defer { requests.removeAll() }
        return requests
    }
}

extension WorkspaceModel {
    /// How long a move runs before it says so. A big folder's links are planned and rewritten
    /// before the file tree changes, which otherwise looks as if nothing is happening.
    private static let moveProgressDelay = Duration.seconds(1)

    /// Says that `path` is being moved, once that has taken a moment.
    /// - Returns: What to call as the move ends; another message by then stays.
    func startShowingMoveProgress(of path: VaultPath) -> () -> Void {
        let message = "Moving “\(path.name)”…"
        let showing = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.moveProgressDelay) } catch { return }
            self?.notice = message
        }
        return { [weak self] in
            showing.cancel()
            if self?.notice == message { self?.notice = nil }
        }
    }

    /// Notes in the cloud could not be looked at. A notice, not an alert: a vault with
    /// many such notes would otherwise stop the work at every rename.
    static func describeNotesNotChecked(_ notes: [VaultPath], movedItemName: String) -> String {
        let noteCount = notes.count == 1 ? "1 note is" : "\(notes.count.formatted()) notes are"
        return "\(noteCount) in the cloud and not on this device, so links to “\(movedItemName)” in them could not be updated. "
            + "They may still name it as it was."
    }

    /// Plans the link updates; asks first unless "Automatically update internal links" is on.
    /// - Parameters:
    ///   - textsBeforeMove: When this takes a move back, the notes that one rewrote (`MoveReport.textsBeforeMove`).
    ///   - ask: Asks the question in a sheet that covers the window, whose own question would stay behind it.
    @discardableResult
    func move(_ path: VaultPath, to destination: VaultPath, givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil,
              asking ask: ((PendingMove) -> Void)? = nil) async -> FileMoveOutcome {
        await vaultChangesAskedFor.including {
            await planMove(vaultChangesInTurn.request(path, to: destination, givingBack: textsBeforeMove), asking: ask)
        }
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
