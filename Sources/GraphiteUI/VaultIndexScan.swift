/**
 * File: VaultIndexScan.swift
 * --------------------------
 * Layer: UI
 * Description: How far the open vault's index is: whether a scan runs, how far it has come, whether one has finished, what the
 *              window says of it, and waiting for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// What a window knows of the scans of its vault's index. It asks for no scan itself: `WorkspaceModel` tells it what was asked
/// for, each step of a scan (`indexDidChange`), and that the vault is left.
@MainActor @Observable
final class VaultIndexScan {
    private(set) var isRunning = false
    /// How far the running scan of the vault has come, once it has run long enough to say; nil otherwise.
    private(set) var progress: IndexingProgress?
    /// What the window says of the index: how far the scan is, then how many files there are; empty until a scan is asked for.
    private(set) var message = ""
    /// A scan of the whole vault finished on this launch; tests that fill the index themselves set it too.
    var hasFinished = false
    /// The index finished a scan on an earlier launch: it is complete but for what changed since.
    var hasFinishedOnAnEarlierLaunch = false
    /// Whether what the index answers can be shown as the vault's: after a scan this launch, or from the last one. Acting on a
    /// name no file has still asks for `hasFinished`.
    var isIndexUsable: Bool { hasFinished || hasFinishedOnAnEarlierLaunch }

    /// Notes the last scan found but could not read yet, such as cloud files not downloaded.
    @ObservationIgnored private var unreadFileCount = 0
    /// Those waiting for the scan under way to end (`waitForFirst`).
    @ObservationIgnored private var waits: [AsyncStream<Void>.Continuation] = []
    @ObservationIgnored private let clock: any ApplicationClock

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    // MARK: A scan's steps

    /// A scan was asked for, and starts at once or follows the one that runs.
    func willStart() {
        isRunning = true
        message = "Indexing…"
    }

    func start() {
        willStart()
        progress = nil
    }

    func advance(to progress: IndexingProgress) {
        // A late word of a scan that has ended is not taken.
        guard isRunning, progress.examinedFiles > (self.progress?.examinedFiles ?? 0) else { return }
        self.progress = progress
        message = IndexingProgressWording.message(for: progress)
    }

    /// The scan has read the vault. It still counts as running until `end`, so that what it changed shows first.
    func finish(fileCount: Int, unreadFileCount: Int) {
        hasFinished = true
        self.unreadFileCount = unreadFileCount
        describeIndex(fileCount: fileCount)
    }

    /// - Parameter isAnotherQueued: A scan asked for meanwhile runs next, so whoever waits goes on waiting.
    func end(isAnotherQueued: Bool = false) {
        isRunning = isAnotherQueued
        progress = nil
        if !isAnotherQueued { endWaits() }
    }

    /// The scan stopped before its end, as when the index is emptied for a rebuild.
    func pause() {
        message = "Indexing paused"
        end()
    }

    /// The index could not be opened, scanned or told of a change.
    func needAttention() {
        message = "Index needs attention"
    }

    /// The index is being emptied and is not complete: a link followed meanwhile creates no note.
    func forgetFinishedScans() {
        hasFinished = false
        hasFinishedOnAnEarlierLaunch = false
    }

    /// The vault is being left: nothing said of its scan stays, and nobody waits for it any longer.
    func forgetVault() {
        end()
        message = ""
        forgetFinishedScans()
    }

    /// Says how many files the index holds, unless a scan is about to say so.
    func fileCountDidChange(to fileCount: Int) {
        guard !isRunning, hasFinished else { return }
        describeIndex(fileCount: fileCount)
    }

    private func describeIndex(fileCount: Int) {
        message = fileCount == 1 ? "1 file" : "\(fileCount.formatted()) files"
        if unreadFileCount > 0 { message += " · \(unreadFileCount.formatted()) not yet searchable" }
    }

    // MARK: Waiting

    private static let longestWaitForFirst = Duration.seconds(10)

    /// Waits for the first scan under way, for as long as a person would wait on a tap.
    func waitForFirst() async {
        guard !hasFinished, isRunning else { return }
        let (scanEnd, ended) = AsyncStream.makeStream(of: Void.self)
        waits.append(ended)
        await wait(for: scanEnd, ended, atMost: Self.longestWaitForFirst)
    }

    /// Waits until the vault's scan reports that it read more files or ended, or until `limit` has passed.
    func waitForAdvance(atMost limit: Duration) async {
        guard !hasFinished else { return }
        let (advances, advanced) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking {
            _ = hasFinished
            _ = progress
        } onChange: {
            advanced.finish()
        }
        await wait(for: advances, advanced, atMost: limit)
    }

    private func wait(for end: AsyncStream<Void>, _ ended: AsyncStream<Void>.Continuation, atMost limit: Duration) async {
        let timeLimit = Task { [clock] in
            try? await clock.sleep(for: limit) // Cancelled: what was waited for came first.
            ended.finish()
        }
        for await _ in end {}
        timeLimit.cancel()
    }

    /// Whoever waits for the scan goes on without it.
    func endWaits() {
        for wait in waits { wait.finish() }
        waits = []
    }
}
