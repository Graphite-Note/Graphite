/**
 * File: ReportedVaultChanges.swift
 * --------------------------------
 * Layer: Apple
 * Description: Gathers the changes a vault monitor reports, so the main actor is called once for all that came
 *              while it was busy instead of once for each.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import Synchronization

/// The changes a `VaultMonitor` reported and nobody has taken yet. A sync, or a tool that writes inside the vault,
/// makes macOS report thousands of files within a second, each on its own; one task on the main actor for each of
/// them kept the windows from answering.
public final class ReportedVaultChanges: Sendable {
    private struct Waiting {
        var locations: Set<URL> = []
        /// Whether someone was already asked to take what waits.
        var isToBeTaken = false
    }

    private let waiting = Mutex(Waiting())

    public init() {}

    /// Keeps a change until it is taken; nil is a change somewhere in the vault. True for the first one since the last
    /// taking: its reporter is the one to have them taken.
    public func add(_ changedLocation: URL?) -> Bool {
        waiting.withLock { waiting in
            if let changedLocation { waiting.locations.insert(changedLocation) }
            defer { waiting.isToBeTaken = true }
            return !waiting.isToBeTaken
        }
    }

    /// Every change that waited, once; empty when the only one could not be named.
    public func takeAll() -> Set<URL> {
        waiting.withLock { waiting in
            defer { waiting = Waiting() }
            return waiting.locations
        }
    }
}
