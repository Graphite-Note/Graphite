/**
 * File: WorkspaceMovesUnderWay.swift
 * ----------------------------------
 * Layer: UI
 * Description: Moves and renames, counted while they run, so that quitting and closing the window wait until every note
 *              they change is written, and the moves that wait behind another's question.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Plans the link updates; asks first unless "Automatically update internal links" is on.
    /// - Parameters:
    ///   - textsBeforeMove: When this takes a move back, the notes that one rewrote (`MoveReport.textsBeforeMove`).
    ///   - ask: Asks the question in a sheet that covers the window, whose own question would stay behind it.
    @discardableResult
    func move(_ path: VaultPath, to destination: VaultPath, givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil,
              asking ask: ((PendingMove) -> Void)? = nil) async -> FileMoveOutcome {
        await workUnderWay.changesAskedFor.including {
            await planMove(vaultChangesInTurn.request(path, to: destination, givingBack: textsBeforeMove), asking: ask)
        }
    }

    /// Moves an item and waits for the whole move, also where the person is asked whether to update links or the move waits
    /// behind another.
    /// - Parameter answerDeadline: How long the item may be neither asked about nor moving before the question counts as dismissed.
    /// - Returns: `.moved` or `.refused`; `.refused(.cancelled)` when the question was dismissed.
    func moveAndAwaitAnswer(_ path: VaultPath, to destination: VaultPath, answerDeadline: Duration) async -> FileMoveOutcome {
        linkUpdateQuestions.forgetOutcome(ofMoveOf: path)
        let outcome = await move(path, to: destination)
        switch outcome {
        case .moved, .refused: return outcome
        case .awaitingAnswer, .queued: return await linkUpdateQuestions.outcome(ofMoveOf: path, answerDeadline: answerDeadline)
        }
    }

    /// The person's answer to "Update links?". The move is passed in: the dialog clears
    /// `linkUpdateQuestions.current` as it closes, before its button's action runs. Dismissing the question
    /// without an answer cancels the moves queued behind it too.
    /// - Parameter ask: Asks the questions of the queued moves in a sheet that covers the window, as in `move(_:to:asking:)`.
    func resolve(_ question: PendingMove, updatesLinks: Bool, alwaysUpdates: Bool = false, asking ask: ((PendingMove) -> Void)? = nil) async {
        // From the answer on, with the moves queued behind it: what is saved first can take a while.
        await workUnderWay.changesAskedFor.including {
            await carryOutAnswer(to: question, updatesLinks: updatesLinks, alwaysUpdates: alwaysUpdates, asking: ask)
        }
    }
}
