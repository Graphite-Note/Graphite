/**
 * File: ReadAloudLeftovers.swift
 * ------------------------------
 * Layer: Apple
 * Description: Deletes the voices Read Aloud downloaded and the audio it saved, which nothing in Graphite uses or lists
 *              since Read Aloud was removed on 2026-12-22.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import os

/// What Read Aloud left in Graphite's own folders on a device: up to a few gigabytes of voices, and passages saved as
/// audio. A vault's `.graphite/pronunciations.json` is not among them: it is the person's own file, in their vault.
public enum ReadAloudLeftovers {
    /// The identifier of the background session that downloaded the voices.
    private static let voiceDownloadSessionIdentifier = "com.graphite.study.voice-downloads"

    /// Looks for the leftovers off the main thread and deletes them. A launch without any, which is every one after the
    /// first, looks for two folders and does nothing else; one that could not delete them all tries again at the next.
    public static func removeInBackground() {
        // Outside its sandbox, as in a command-line build, the Mac's Application Support folder is every app's.
        #if os(macOS)
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil else { return }
        #endif
        Task.detached(priority: .background) {
            await remove(from: .system, cancelVoiceDownloads: cancelVoiceDownloads)
        }
    }

    /// Deletes the leftovers in `applicationFolders`.
    /// - Parameter cancelVoiceDownloads: Called before the voices are deleted, and only when there are any: a download
    ///   that was running when Graphite was last closed goes on without it, in the system's own process.
    static func remove(from applicationFolders: ApplicationFolders, cancelVoiceDownloads: () async -> Void) async {
        let voices = (applicationFolders.applicationSupportFolder ?? URL.applicationSupportDirectory)
            .appendingPathComponent("Voices", isDirectory: true)
        let savedAudio = (applicationFolders.cachesFolder ?? URL.cachesDirectory)
            .appendingPathComponent("ReadAloudAudio", isDirectory: true)
        if FileManager.default.fileExists(atPath: voices.path) { await cancelVoiceDownloads() }
        for folder in [voices, savedAudio] where FileManager.default.fileExists(atPath: folder.path) {
            do {
                try FileManager.default.removeItem(at: folder)
            } catch {
                Logger(subsystem: "com.graphite.study", category: "ReadAloudLeftovers")
                    .error("\(folder.lastPathComponent, privacy: .public) is not deleted: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func cancelVoiceDownloads() async {
        let session = URLSession(configuration: .background(withIdentifier: voiceDownloadSessionIdentifier))
        for task in await session.allTasks { task.cancel() }
        session.invalidateAndCancel()
    }
}
