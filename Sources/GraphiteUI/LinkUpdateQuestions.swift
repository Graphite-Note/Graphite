/**
 * File: LinkUpdateQuestions.swift
 * -------------------------------
 * Layer: UI
 * Description: The question "Update links?" of a window, the moves that wait behind it, and how those answered ended.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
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

/// Holds one question at a time, and tells whoever asked for a move how it ended. Making the move is
/// `WorkspaceFileManagement.swift`'s.
@MainActor @Observable
final class LinkUpdateQuestions {
    /// A move whose link updates wait for the person's answer. The dialog clears it as it closes.
    var current: PendingMove?
    /// How each move that waited for the person's answer ended, by the path it was asked for with, until whoever waited for
    /// it (a plugin's rename) takes it.
    @ObservationIgnored private var outcomes: [VaultPath: FileMoveOutcome] = [:]
    /// Paths whose answer is being carried out, from the answer until all of it is done; by then each has an outcome or a
    /// question of its own.
    @ObservationIgnored private var pathsBeingAnswered: Set<VaultPath> = []

    /// Drops the question and the outcomes of the vault being left, whose paths mean nothing in the next.
    func forgetVault() {
        current = nil
        outcomes = [:]
    }

    // MARK: Asking

    /// What a move asked for now comes to while a question is open: one question is asked at a time, and the rest wait for
    /// its answer.
    /// - Returns: Nil when no question is open.
    func outcomeWhileAsking(_ request: RequestedMove) -> FileMoveOutcome? {
        if let current, current.request.path == request.path { return .awaitingAnswer }
        return queueBehindCurrent(request) ? .queued : nil
    }

    /// Lets a move wait for the answer to the open question.
    /// - Returns: False when no question is open.
    func queueBehindCurrent(_ request: RequestedMove) -> Bool {
        guard let current else { return false }
        current.queuedMoves.append(request)
        return true
    }

    /// Asks `question`, or lets its moves wait behind the one already open.
    func askInTurn(_ question: PendingMove) {
        guard let current else { return current = question }
        for request in [question.request] + question.queuedMoves.removeAll() { current.queuedMoves.append(request) }
    }

    // MARK: Answers

    /// Runs `carryOut`, which does what the person answered. The question is closed first, and its moves are marked before
    /// the first suspension, so whoever waits for one of them never sees it neither asked about nor moving meanwhile.
    func answering(_ question: PendingMove, _ carryOut: @MainActor () async -> Void) async {
        if current?.id == question.id { current = nil }
        let answeredPaths = Set([question.path] + question.queuedMoves.requests.map { request in request.askedPath })
        pathsBeingAnswered.formUnion(answeredPaths)
        defer { pathsBeingAnswered.subtract(answeredPaths) }
        await carryOut()
    }

    /// The move of `path`, which waited for an answer, ended.
    func record(_ outcome: FileMoveOutcome, ofMoveOf path: VaultPath) {
        outcomes[path] = outcome
    }

    /// Drops how an earlier move of `path` ended, before it is moved again.
    func forgetOutcome(ofMoveOf path: VaultPath) {
        outcomes[path] = nil
    }

    /// Waits for the answer and for the whole move it starts, however long it runs. Only time in which the item is neither
    /// asked about nor moving counts toward the deadline.
    /// - Returns: `.refused(.cancelled)` when the question was dismissed.
    func outcome(ofMoveOf path: VaultPath, answerDeadline: Duration) async -> FileMoveOutcome {
        // Set when the item is first seen neither asked about nor moving; nil while it is.
        var deadline: ContinuousClock.Instant?
        while outcomes[path] == nil {
            let now = ContinuousClock.now
            if isAskedAbout(path) || pathsBeingAnswered.contains(path) {
                deadline = nil
            } else if let deadline {
                if now >= deadline { break }
            } else {
                deadline = now + answerDeadline
            }
            try? await Task.sleep(for: .milliseconds(100)) // Cancellation only shortens the pause; the outcome and the deadline end the wait.
        }
        return outcomes.removeValue(forKey: path) ?? .refused(.cancelled(movedName: path.name))
    }

    /// Whether the open question is about `path`, or its move waits behind that question.
    private func isAskedAbout(_ path: VaultPath) -> Bool {
        guard let current else { return false }
        return current.path == path || current.queuedMoves.requests.contains { request in request.askedPath == path }
    }
}
