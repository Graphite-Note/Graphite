/**
 * File: VaultStoreSettingsReading.swift
 * -------------------------------------
 * Layer: Core
 * Description: Reads the vault's settings files beside the store's actor, each on its own, so that a file iCloud has not
 *              downloaded holds up neither a note nor the other settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// What Graphite last read or saved of the settings files, and how often it saved one.
struct SettingsFilesRecord {
    /// Moves with each save, so that a reading that began before one is made again instead of being taken for what the
    /// file says now.
    private(set) var saveCount = 0
    /// The Obsidian settings Graphite last read or saved, which a save without an explicit
    /// starting point compares against: only the keys that differ are written, so a key
    /// Obsidian changed since then keeps its new value.
    var settings: ObsidianSettings?
    /// The appearance settings Graphite last read or saved, as `settings` is for `app.json`.
    var appearance: ObsidianAppearance?

    mutating func countSave() { saveCount += 1 }
}

/// Reading settings files without a turn on the actor. A launch reads eight of them; on the actor they were read one
/// after another, and the note in front waited behind each, for as long as iCloud took to download one.
extension VaultStore {
    /// The largest settings file that is read.
    public static let maximumConfigurationBytes = 1_048_576

    /// Reads the settings file at `relativePath` as `makeSettings` understands it, from nil when there is no file.
    /// - Parameter keep: Keeps what was read as the starting point of a later save.
    nonisolated func readSettingsFile<Settings: Sendable>(
        at relativePath: String, as makeSettings: (Data?) throws -> Settings,
        keeping keep: (inout SettingsFilesRecord, Settings) -> Void = { _, _ in }
    ) async throws -> Settings {
        while true {
            let saveCountBeforeReading = settingsFilesRecord.withLock { record in record.saveCount }
            let settings = try makeSettings(await configurationDataBesideActor(at: relativePath))
            let isStillCurrent = settingsFilesRecord.withLock { record in
                guard record.saveCount == saveCountBeforeReading else { return false }
                keep(&record, settings)
                return true
            }
            if isStillCurrent { return settings }
        }
    }

    /// As `configurationData(at:)`, away from the actor.
    private nonisolated func configurationDataBesideActor(at relativePath: String) async throws -> Data? {
        let path = try VaultPath(relativePath)
        guard try isThere(path) else { return nil }
        let location = try path.url(in: root)
        let writer = writer
        // The reading waits for the download on a thread of its own. `readTogether` would hold the queue on which
        // Foundation coordinates every file of the app, and no other file could be read or closed until the download ended.
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try writer.read(location, maximumBytes: Self.maximumConfigurationBytes).data })
            }
        }
    }
}
