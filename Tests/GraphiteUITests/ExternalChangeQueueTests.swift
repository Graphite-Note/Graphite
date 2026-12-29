/**
 * File: ExternalChangeQueueTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Changes other apps report are gathered, handed on together at the right moment, and dropped or kept as
 *              the vault is left or its window closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The queue alone, on a `ManualClock`: no workspace, no vault and no file.
@MainActor
final class ExternalChangeQueueTests: XCTestCase {
    /// What the queue handed on, in order.
    private final class ReceivedBatches {
        var batches: [Set<URL>] = []
    }

    private let clock = ManualClock()
    private let received = ReceivedBatches()
    private let note = URL(fileURLWithPath: "/vault/Note.md")
    private let picture = URL(fileURLWithPath: "/vault/Picture.png")

    private func makeQueue() -> ExternalChangeQueue {
        ExternalChangeQueue(clock: clock) { [received] changedLocations in received.batches.append(changedLocations) }
    }

    private func advanceOnceWaiting(by duration: Duration) async throws {
        try await clock.awaitPendingSleepers()
        clock.advance(by: duration)
        await ManualClock.letResumedTasksRun()
    }

    func testChangesReportedCloseTogetherAreHandedOnAsOneBatch() async throws {
        let queue = makeQueue()
        queue.report([note])
        try await advanceOnceWaiting(by: .milliseconds(300))
        queue.report([picture])
        try await advanceOnceWaiting(by: .milliseconds(499))
        XCTAssertEqual(received.batches, [], "The second report started the pause again.")

        clock.advance(by: .milliseconds(1))
        try await waitUntil("the batch is handed on") { self.received.batches == [[self.note, self.picture]] }
        XCTAssertFalse(queue.hasUnreadChanges)
    }

    func testAChangeSomewhereInTheVaultIsHandedOnWithoutALocation() async throws {
        let queue = makeQueue()
        queue.report([])
        XCTAssertTrue(queue.hasUnreadChanges)
        try await advanceOnceWaiting(by: .milliseconds(500))
        try await waitUntil("the batch is handed on") { self.received.batches == [[]] }
    }

    func testForgottenChangesAreNeverHandedOn() async throws {
        let queue = makeQueue()
        queue.report([note])
        try await clock.awaitPendingSleepers()
        queue.forgetWaitingChanges()
        XCTAssertFalse(queue.hasUnreadChanges)

        queue.report([picture])
        try await advanceOnceWaiting(by: .seconds(3))
        try await waitUntil("only the later change is handed on") { self.received.batches == [[self.picture]] }
    }

    func testChangesWaitingAsTheWindowClosesStayUnread() async throws {
        let queue = makeQueue()
        queue.report([note])
        try await clock.awaitPendingSleepers()
        queue.stopWaiting()
        clock.advance(by: .seconds(3))
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(received.batches, [])
        XCTAssertTrue(queue.hasUnreadChanges, "The index is told that it has not seen them.")
    }

    func testABatchBeingReadCountsAsUnreadAndIsNotStoppedByALaterReport() async throws {
        let (readingMayEnd, endReading) = AsyncStream.makeStream(of: Void.self)
        let received = received
        let queue = ExternalChangeQueue(clock: clock) { changedLocations in
            for await _ in readingMayEnd { break }
            // Cancelled, the batch would be recorded as empty.
            received.batches.append(Task.isCancelled ? [] : changedLocations)
        }
        queue.report([note])
        try await advanceOnceWaiting(by: .milliseconds(500))
        XCTAssertTrue(queue.hasUnreadChanges)

        queue.report([picture])
        endReading.yield()
        try await waitUntil("the first batch is read to its end") { received.batches == [[self.note]] }
        queue.forgetWaitingChanges()
        XCTAssertFalse(queue.hasUnreadChanges)
    }
}
