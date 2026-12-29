/**
 * File: ConflictVersionTracker.swift
 * ----------------------------------
 * Layer: UI
 * Description: Which files of the open vault have versions a file provider kept beside them, found off the main thread.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteApple

/// Finds the files that iCloud or another file provider kept other versions of, after they were changed in two places,
/// and marks them. It only asks: listing a file's versions and deciding about them is `WorkspaceConflictVersions.swift`'s.
@MainActor @Observable
final class ConflictVersionTracker {
    /// The most paths that wait to be checked, so a huge folder cannot queue work without end.
    /// A file given up is checked when its row comes on screen or it opens.
    static let maximumPendingChecks = 5_000
    /// Files checked between two looks at whether the check is still wanted.
    private static let checksPerBatch = 100

    /// Files known to have versions kept beside them.
    var conflictedPaths: Set<VaultPath> = []
    /// The Versions sheet on screen.
    var request: ConflictVersionsRequest?

    /// Asks the file providers, and acts on their versions; a test gives its own.
    @ObservationIgnored var store: any ConflictVersionStore = FileProviderConflictVersions()
    @ObservationIgnored private(set) var pendingChecks: [VaultPath] = []
    /// The same paths as `pendingChecks`, to tell at once whether one is waiting.
    @ObservationIgnored private var pendingPaths: Set<VaultPath> = []
    /// Files asked about, or waiting to be, since the vault opened.
    @ObservationIgnored private var checkedPaths: Set<VaultPath> = []
    @ObservationIgnored var checkTask: Task<Void, Never>?
    /// The open vault's folder, or nil while no vault is open.
    @ObservationIgnored private let vaultRoot: @MainActor () -> URL?

    init(vaultRoot: @escaping @MainActor () -> URL?) {
        self.vaultRoot = vaultRoot
    }

    // MARK: Asking

    /// Looks for kept versions of these files, off the main thread, and marks the files
    /// that have them. Only files the sidebar lists or a tab shows are ever asked about. These
    /// are files that changed, or a tab shows, so the oldest requests are the ones given up.
    func check(_ paths: some Sequence<VaultPath>) {
        guard vaultRoot() != nil else { return }
        for path in paths where pendingPaths.insert(path).inserted {
            pendingChecks.append(path)
            checkedPaths.insert(path)
        }
        giveUpOldestChecksBeyondLimit()
        startPendingChecks()
    }

    /// Asks about the files of a listing that were not asked about since the vault opened: a
    /// version a file gains or loses is reported as a change to it, which asks again. A listing
    /// larger than the most that can wait keeps its first files, the rows a list starts with, and
    /// a file beyond them is asked about when its row comes on screen (`checkRowShown`).
    func check(listedFiles paths: some Sequence<VaultPath>) {
        guard vaultRoot() != nil else { return }
        for path in paths where !checkedPaths.contains(path) {
            guard pendingChecks.count < Self.maximumPendingChecks else { break }
            pendingPaths.insert(path)
            pendingChecks.append(path)
            checkedPaths.insert(path)
        }
        startPendingChecks()
    }

    /// A file's row came on screen: it is asked about next, unless it already was.
    func checkRowShown(_ path: VaultPath) {
        guard vaultRoot() != nil, !checkedPaths.contains(path) else { return }
        pendingChecks.insert(path, at: 0)
        pendingPaths.insert(path)
        checkedPaths.insert(path)
        if pendingChecks.count > Self.maximumPendingChecks { forgetPendingCheck(of: pendingChecks.removeLast()) }
        startPendingChecks()
    }

    /// Asks about one file now and marks it or takes its mark away, once the person decided about its versions.
    func checkNow(_ path: VaultPath) async {
        guard let root = vaultRoot() else { return }
        apply(await Self.states(of: [path], root: root, store: store))
    }

    // MARK: Marks

    /// Marks a file whose versions were just listed, or takes its mark away when it has none.
    func mark(_ path: VaultPath, hasVersions: Bool) {
        apply([path: hasVersions])
    }

    /// Keeps the marks on a moved file or folder, and drops those of a deleted one.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath?) {
        let affectedPaths = conflictedPaths.filter { path in path.isInside(oldPath) }
        guard !affectedPaths.isEmpty else { return }
        var updatedPaths = conflictedPaths.subtracting(affectedPaths)
        if let newPath {
            // A path that cannot be named at the new place keeps no mark there.
            updatedPaths.formUnion(affectedPaths.compactMap { path in try? path.replacingPrefix(oldPath, with: newPath) })
        }
        conflictedPaths = updatedPaths
    }

    /// Forgets what is known and waiting, as when another vault opens.
    func forgetVault() {
        checkTask?.cancel(); checkTask = nil
        pendingChecks = []
        pendingPaths = []
        checkedPaths = []
        if !conflictedPaths.isEmpty { conflictedPaths = [] }
        request = nil
    }

    // MARK: Work under way

    private func giveUpOldestChecksBeyondLimit() {
        let givenUpCount = pendingChecks.count - Self.maximumPendingChecks
        guard givenUpCount > 0 else { return }
        for path in pendingChecks.prefix(givenUpCount) { forgetPendingCheck(of: path) }
        pendingChecks.removeFirst(givenUpCount)
    }

    private func forgetPendingCheck(of path: VaultPath) {
        pendingPaths.remove(path)
        checkedPaths.remove(path)
    }

    private func startPendingChecks() {
        guard checkTask == nil, !pendingChecks.isEmpty else { return }
        checkTask = Task(priority: .utility) { [weak self] in await self?.runPendingChecks() }
    }

    private func runPendingChecks() async {
        while !pendingChecks.isEmpty, !Task.isCancelled {
            guard let root = vaultRoot() else { break }
            let batch = takeNextBatch()
            let states = await Self.states(of: batch, root: root, store: store)
            // Another vault may have opened meanwhile; its check starts afresh.
            guard !Task.isCancelled, vaultRoot() == root else { return }
            apply(states)
        }
        checkTask = nil
    }

    private func takeNextBatch() -> [VaultPath] {
        let batch = Array(pendingChecks.prefix(Self.checksPerBatch))
        pendingChecks.removeFirst(batch.count)
        pendingPaths.subtract(batch)
        return batch
    }

    /// Asks the provider about each file. Runs off the main actor; stops between files
    /// once it is cancelled.
    private nonisolated static func states(of paths: [VaultPath], root: URL, store: any ConflictVersionStore) async -> [VaultPath: Bool] {
        var states: [VaultPath: Bool] = [:]
        for path in paths {
            guard !Task.isCancelled else { break }
            // A path that cannot be a location in the vault has no versions to ask about.
            guard let location = try? path.url(in: root) else { continue }
            states[path] = store.hasConflictVersions(at: location)
        }
        return states
    }

    private func apply(_ states: [VaultPath: Bool]) {
        var updatedPaths = conflictedPaths
        for (path, hasConflictVersions) in states {
            if hasConflictVersions { updatedPaths.insert(path) } else { updatedPaths.remove(path) }
        }
        // Rows and banners read the set, so it changes only when its content does.
        if updatedPaths != conflictedPaths { conflictedPaths = updatedPaths }
    }
}
