/**
 * File: ExternalChangeQueue.swift
 * -------------------------------
 * Layer: UI
 * Description: Changes other apps make in the vault, gathered until their reports settle and then handed on together.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// Gathers the changes other apps report in the open vault and hands them on in one batch once reports pause, or
/// after a longest wait while more keep coming. It decides when, and never looks at the files; what is done with a batch
/// is `handleBatch`'s, which the workspace gives it.
@MainActor
final class ExternalChangeQueue {
    /// How long reported changes settle before they are handed on.
    private static let settlingDelay = Duration.milliseconds(500)
    /// The longest a reported change waits while more keep coming, as during a long sync.
    private static let maximumDelay = Duration.seconds(2)

    private let clock: any ApplicationClock
    private let handleBatch: @MainActor (Set<URL>) async -> Void
    private var waitingChanges: Set<URL> = []
    /// When, on `clock`, the oldest change waiting was reported. Set as well for a change somewhere in the vault, which
    /// names no location.
    private var firstWaitingReportTime: Duration?
    private var wait: Task<Void, Never>?
    private var batchesUnderWay = 0

    init(clock: any ApplicationClock, handleBatch: @escaping @MainActor (Set<URL>) async -> Void) {
        self.clock = clock
        self.handleBatch = handleBatch
    }

    /// Whether changes were reported that nothing has read yet, or not to the end.
    var hasUnreadChanges: Bool { firstWaitingReportTime != nil || batchesUnderWay > 0 }

    /// Records changes reported together; none named is a change somewhere in the vault.
    func report(_ changedLocations: Set<URL>) {
        waitingChanges.formUnion(changedLocations)
        let now = clock.now
        let firstReport = firstWaitingReportTime ?? now
        firstWaitingReportTime = firstReport
        startWaiting(for: Self.deadline(firstReport: firstReport, latestReport: now) - now)
    }

    /// Stops the wait and keeps what was reported as unread, as when the window closes.
    func stopWaiting() {
        wait?.cancel()
    }

    /// Stops the wait and drops what was reported, when another vault opens.
    func forgetWaitingChanges() {
        stopWaiting()
        _ = takeWaitingChanges()
    }

    /// When a batch is handed on: once reports pause for `settlingDelay`, but no later than
    /// `maximumDelay` after the first change waiting for it.
    static func deadline(firstReport: Duration, latestReport: Duration) -> Duration {
        min(latestReport + settlingDelay, firstReport + maximumDelay)
    }

    private func startWaiting(for delay: Duration) {
        wait?.cancel()
        wait = Task { [clock] in
            do { try await clock.sleep(for: delay) } catch { return }
            // A report that came just as the wait ended waits for these changes too.
            guard !Task.isCancelled else { return }
            // The changes taken here are this task's alone: a report that comes while they are looked at starts a wait
            // of its own. Cancelling this task would end the index's answers early, and an embed would keep its old text.
            wait = nil
            await handOn(takeWaitingChanges())
        }
    }

    private func takeWaitingChanges() -> Set<URL> {
        defer { waitingChanges.removeAll(); firstWaitingReportTime = nil }
        return waitingChanges
    }

    private func handOn(_ changedLocations: Set<URL>) async {
        batchesUnderWay += 1
        defer { batchesUnderWay -= 1 }
        await handleBatch(changedLocations)
    }
}
