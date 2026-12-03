/**
 * File: VaultIndexScanProgress.swift
 * ----------------------------------
 * Layer: Index
 * Description: How a scan of the whole vault tells how far it has come, now and then while it runs, so a window can say
 *              "Indexing 3,412 of 8,000 files" while search is used with what is indexed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

/// What a scan is asked to tell, and to whom.
public struct ScanProgressRequest: Sendable {
    /// How many files the vault is expected to have; when nil, the number of files the index holds when the scan starts.
    public let expectedFileCount: Int?
    /// Told how far the scan has come, at most once per `interval`. It runs off the main actor and must only pass the value on.
    public let tell: @Sendable (IndexingProgress) -> Void
    /// The shortest time between two reports, and the time before the first.
    public let interval: Duration

    public init(expectedFileCount: Int?, interval: Duration = .milliseconds(400), tell: @escaping @Sendable (IndexingProgress) -> Void) {
        self.expectedFileCount = expectedFileCount
        self.interval = interval
        self.tell = tell
    }
}

/// Passes a scan's progress on at a steady, slow pace: once per interval at most, and not at all in the first one, since a
/// scan of a vault that has not changed ends within it and a number that flashes by says nothing. The scan calls it once per
/// chunk of files, never once per file.
struct ScanProgressReporter {
    private let request: ScanProgressRequest
    private let expectedFiles: Int?
    private let clock: ContinuousClock
    private var nextReport: ContinuousClock.Instant

    init(request: ScanProgressRequest, expectedFiles: Int?, clock: ContinuousClock = ContinuousClock()) {
        self.request = request
        self.expectedFiles = expectedFiles
        self.clock = clock
        nextReport = clock.now + request.interval
    }

    mutating func examined(_ fileCount: Int) {
        guard clock.now >= nextReport else { return }
        nextReport = clock.now + request.interval
        request.tell(IndexingProgress(examinedFiles: fileCount, expectedFiles: expectedFiles))
    }
}

extension VaultIndex {
    /// The reporter of a scan that was asked for progress; nil when it was not.
    func scanProgressReporter(for request: ScanProgressRequest?) throws -> ScanProgressReporter? {
        guard let request else { return nil }
        let heldFileCount = try request.expectedFileCount
            ?? readThroughTheWriter { database in try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM files") ?? 0 }
        return ScanProgressReporter(request: request, expectedFiles: heldFileCount > 0 ? heldFileCount : nil)
    }
}
