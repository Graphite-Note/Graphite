/**
 * File: EmbeddedMediaAudioSession.swift
 * -------------------------------------
 * Layer: UI
 * Description: What an embedded recording or video needs before it is heard: on iOS and iPadOS a playback audio
 *              session, heard in silent mode, as a media player's is, and its file on the device, downloaded
 *              from iCloud first when the vault there holds it only, as a picture's thumbnail needs too.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import AVFoundation
import OSLog
import GraphiteCore

/// The app's audio session while an embedded recording or video plays. With nothing set, iOS gives an app the
/// solo ambient session, which is silent while an iPhone is in silent mode: a player embedded in a note showed
/// its time running and made no sound. Pressing Play makes it a playback session first, as in Obsidian, Music
/// and Safari's players, unless a session that plays already is in use, as a recording's.
/// The Mac has no audio session.
enum EmbeddedMediaAudioSession {
    private static let log = Logger(subsystem: "com.graphite.study", category: "EmbeddedMedia")

    /// Makes the session one a player is heard in and activates it. A process that hosts tests leaves the session
    /// alone, as it plays nothing aloud (`AudioOutputRoute`).
    static func prepareToPlay() {
        #if os(iOS)
        guard AudioOutputRoute.thisProcess == .speakers else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            // A playback session and a recording's play-and-record session are kept.
            if session.category != .playback && session.category != .playAndRecord { try session.setCategory(.playback, mode: .default) }
            try session.setActive(true)
            log.info("Embedded media plays in the \(session.category.rawValue, privacy: .public) session")
        } catch {
            // Played in the session there is; only silent mode may then mute it.
            log.error("The playback audio session could not be set: \(String(describing: error), privacy: .public)")
        }
        #endif
    }
}

/// A recording of an iCloud vault that this device has not downloaded yet: its player found no file, showed 0:00
/// and played nothing. It is downloaded through a coordinated read, which iCloud answers once the file is here,
/// before its player is made.
enum EmbeddedMediaDownload {
    private static let log = Logger(subsystem: "com.graphite.study", category: "EmbeddedMedia")

    /// Whether iCloud holds the file at `location` and this device does not. A file outside iCloud is local.
    static func isNotDownloaded(_ location: URL) -> Bool {
        // A URL keeps the values it read: read again, so a file downloaded since is seen.
        var currentLocation = location
        currentLocation.removeAllCachedResourceValues()
        let status = (try? currentLocation.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus // Unknown: local.
        return status == .notDownloaded
    }

    /// Returns once the file at `location` is on this device, downloading it first when only iCloud has it.
    /// - Parameter evenWhenDownloaded: Reads through the cloud also when the file says it is here, for a video whose
    ///   contents here could not be read (`EmbeddedVideoPoster.Availability.inCloud`).
    static func makeLocal(_ location: URL, evenWhenDownloaded: Bool = false) async {
        guard evenWhenDownloaded || isNotDownloaded(location) else { return }
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        // Asked for without holding a thread: a grid of pictures waits for many downloads at once.
        await withCheckedContinuation { continuation in
            NSFileCoordinator().coordinate(with: [.readingIntent(with: location, options: [])], queue: queue) { coordinationError in
                if let coordinationError {
                    log.error("A file could not be downloaded from iCloud: \(String(describing: coordinationError), privacy: .public)")
                }
                continuation.resume()
            }
        }
    }

    /// As `makeLocal(_:)`, for a caller that can be cancelled: a cancelled one stops waiting at once and throws. The download
    /// goes on, so the file is here the next time.
    static func makeLocalUnlessCancelled(_ location: URL) async throws {
        guard isNotDownloaded(location) else { return }
        let (download, ended) = AsyncStream.makeStream(of: Void.self)
        Task {
            await makeLocal(location)
            ended.finish()
        }
        for await _ in download {}
        try Task.checkCancellation()
    }
}

extension EmbeddedMediaPlayback {
    /// Plays the recording or video in a session it is heard in.
    func play() {
        EmbeddedMediaAudioSession.prepareToPlay()
        player.play()
    }
}
