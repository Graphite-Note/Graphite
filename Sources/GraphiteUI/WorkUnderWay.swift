/**
 * File: WorkUnderWay.swift
 * ------------------------
 * Layer: UI
 * Description: Counts pieces of work that run at the same time, so that quitting can wait for all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

/// Work begun and not ended yet, such as a window's moves and renames.
@MainActor
final class WorkUnderWay {
    private var runningCount = 0
    private var waits: [CheckedContinuation<Void, Never>] = []

    var isEmpty: Bool { runningCount == 0 }

    /// Runs `work`, which counts as under way until it returns.
    func including<Outcome>(_ work: @MainActor () async throws -> Outcome) async rethrows -> Outcome {
        runningCount += 1
        defer { workEnded() }
        return try await work()
    }

    /// Returns once nothing is under way, work that began meanwhile included.
    func waitUntilAllEnded() async {
        while !isEmpty {
            await withCheckedContinuation { continuation in waits.append(continuation) }
        }
    }

    private func workEnded() {
        runningCount -= 1
        guard isEmpty else { return }
        for wait in waits { wait.resume() }
        waits = []
    }
}
