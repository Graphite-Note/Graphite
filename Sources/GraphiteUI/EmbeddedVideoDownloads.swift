/**
 * File: EmbeddedVideoDownloads.swift
 * ----------------------------------
 * Layer: UI
 * Description: The videos of a vault kept in iCloud or another cloud, on this device: downloading one without playing
 *              it, offloading one without deleting the file, Keep Downloaded, the device's offload delay and the passes
 *              that offload the videos it makes due, and offloading every video of the vault at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

import Foundation
import OSLog
import SwiftUI
import GraphiteCore

extension EmbeddedMediaDownload {
    /// Whether a cloud keeps the file, iCloud or a provider such as Google Drive, so it can be downloaded and offloaded. A
    /// file kept only on this device is not.
    static func isInCloud(_ location: URL) -> Bool {
        var currentLocation = location
        currentLocation.removeAllCachedResourceValues()
        return (try? currentLocation.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem ?? false // Unknown: on this device only.
    }

    /// The cloud's name as the embed says it: iCloud for iCloud Drive, "the cloud" for another provider.
    static func cloudName(of location: URL) -> String {
        VaultLocationWords.isInICloudDrive(location) ? "iCloud" : "the cloud"
    }

    /// Where the cloud's answers are waited for: on a Mac iCloud answered one to three minutes after asking (2026-12-07),
    /// too long to hold a thread of Swift's cooperative pool.
    private static let offloadingQueue = DispatchQueue(label: "com.graphite.study.video-offload", qos: .userInitiated, attributes: .concurrent)

    /// Offloads the file: it stays in the vault and in the cloud, and only its contents leave this device until it is
    /// downloaded again. Never deletes it. Nothing watches the file while the cloud answers, as a file presenter on it made
    /// iCloud refuse. Throws when the cloud refuses, as for a file it has not finished uploading.
    static func offload(_ location: URL) async throws {
        try await withCheckedThrowingContinuation { (answer: CheckedContinuation<Void, any Error>) in
            offloadingQueue.async {
                answer.resume(with: Result { try FileManager.default.evictUbiquitousItem(at: location) })
            }
        }
        // The poster kept for the file was read from its contents, which are gone.
        EmbeddedVideoPosters.shared.forget(location)
    }
}

/// The players of every window that have a video open now, shared by the windows (`ProcessServices.openVideos`): a pass of
/// one window took the file from under a video playing in another.
@MainActor
final class OpenVideos {
    private let playbacks = NSHashTable<EmbeddedMediaPlayback>.weakObjects()

    func add(_ playback: EmbeddedMediaPlayback) { playbacks.add(playback) }

    /// The files of the players that were not let go yet.
    var locations: [URL] { playbacks.allObjects.map(\.location) }

    /// Whether a player has the file at `location` open, whichever form of its URL reached it.
    func contains(_ location: URL) -> Bool { playbacks.allObjects.contains { playback in playback.plays(location) } }
}

/// The videos of the open vault on this device, for its video embeds and Settings › Files and Links › Videos. Everything
/// it keeps is the device's own (`VideoDownloadRecords`): the vault is never written.
@MainActor @Observable
final class VideoDownloads {
    nonisolated private static let log = Logger(subsystem: "com.graphite.study", category: "EmbeddedMedia")

    /// The open vault's folder, while one is open.
    private(set) var vaultRoot: URL?
    /// Whether the open vault's folder is in a cloud: only then can its videos be downloaded or offloaded.
    private(set) var vaultIsInCloud = false
    /// The device's Offload Watched Videos.
    private(set) var offloadDelay: VideoOffloadDelay = .never
    /// Changed when a video is kept or let go, so the embeds' menus show it.
    private(set) var keptPathsVersion = 0
    @ObservationIgnored private var records: VideoDownloadRecords?
    @ObservationIgnored private var defaults: UserDefaults?
    /// The players that have a video open now, in this window or another: their files are left by every pass.
    @ObservationIgnored private let openVideos: OpenVideos
    /// The videos this window is offloading, which its next pass leaves alone meanwhile. Another window's pass may ask the
    /// cloud again for the same file; the second request fails and is logged.
    @ObservationIgnored private var locationsBeingOffloaded: Set<URL> = []
    /// The time the delay is counted in; tests set their own.
    @ObservationIgnored var clock: () -> Date = Date.init
    /// Offloads a video whose player was let go; tests set their own, as only a file in a cloud can be offloaded.
    @ObservationIgnored var offloadReleasedVideo: @MainActor (URL) async throws -> Void = { location in try await EmbeddedMediaDownload.offload(location) }

    /// - Parameter openVideos: The one every window shares; a window on its own, as in tests, needs none.
    init(openVideos: OpenVideos = OpenVideos()) {
        self.openVideos = openVideos
    }

    /// Takes the vault that opened. A device that never chose a delay takes When Its Note Closes from a vault that kept
    /// its videos in iCloud (`MediaSettings`, the setting of 2026-12-07).
    /// `isInCloud` says whether a cloud keeps the vault's folder (`EmbeddedMediaDownload.isInCloud`): the caller asks,
    /// away from the main thread, as the system's first answer took 8 to 10 ms (2026-12-22).
    func useVault(root: URL?, isInCloud: Bool = false, identifier: UUID?, vaultSettings: MediaSettings, defaults: UserDefaults) {
        vaultRoot = root
        self.defaults = defaults
        records = identifier.map { identifier in VideoDownloadRecords(defaults: defaults, vaultIdentifier: identifier) }
        vaultIsInCloud = isInCloud
        if VideoDownloadRecords.chosenOffloadDelay(in: defaults) == nil, vaultSettings.keepsVideosInICloud {
            VideoDownloadRecords.setOffloadDelay(.whenNoteCloses, in: defaults)
        }
        offloadDelay = VideoDownloadRecords.chosenOffloadDelay(in: defaults) ?? .never
        keptPathsVersion += 1
    }

    /// Chooses the device's delay, for every vault on it, and offloads what it makes due.
    func setOffloadDelay(_ delay: VideoOffloadDelay) async {
        guard let defaults else { return }
        VideoDownloadRecords.setOffloadDelay(delay, in: defaults)
        offloadDelay = delay
        await offloadDueVideos()
    }

    /// The video's path in the vault, which names it in the device's records; nil outside the vault.
    private func relativePath(of location: URL) -> String? {
        guard let vaultRoot else { return nil }
        let rootPath = vaultRoot.standardizedFileURL.path
        let path = location.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }

    // MARK: One video

    /// Whether the video was chosen with Keep Downloaded.
    func isKeptDownloaded(_ location: URL) -> Bool {
        _ = keptPathsVersion
        guard let records, let path = relativePath(of: location) else { return false }
        return records.keptPaths.contains(path)
    }

    /// Keep Downloaded: a kept video is downloaded and left by the delay and by Offload All Videos.
    func setKeptDownloaded(_ isKept: Bool, _ location: URL) async {
        guard let records, let path = relativePath(of: location) else { return }
        if isKept { records.keptPaths.insert(path) } else { records.keptPaths.remove(path) }
        keptPathsVersion += 1
        if isKept { await download(location) }
    }

    /// Downloads the video without playing it; the delay counts from now.
    func download(_ location: URL) async {
        await EmbeddedMediaDownload.makeLocal(location)
        recordUse(of: location)
    }

    /// Offloads the video, chosen by hand, which also lets go of Keep Downloaded. The file stays in the vault and the cloud.
    func offload(_ location: URL) async throws {
        if let records, let path = relativePath(of: location), records.keptPaths.contains(path) {
            records.keptPaths.remove(path)
            keptPathsVersion += 1
        }
        try await EmbeddedMediaDownload.offload(location)
    }

    /// Whether a video Play downloads is offloaded once its player is let go: the delay is When Its Note Closes, and the
    /// video is not kept downloaded.
    func offloadsWhenReleased(_ location: URL) -> Bool {
        offloadDelay == .whenNoteCloses && !isKeptDownloaded(location)
    }

    /// Notes a player that has its video open: every pass leaves its file, and the delay counts from when it is let go.
    func register(_ playback: EmbeddedMediaPlayback) {
        openVideos.add(playback)
        recordUse(of: playback.location)
        // The window may be gone when its players are, and its videos are offloaded all the same.
        playback.whenReleased = { [weak self, openVideos, offloadReleasedVideo] location, offloads in
            Task { @MainActor in
                self?.recordUse(of: location)
                guard offloads, !openVideos.contains(location), self?.isKeptDownloaded(location) != true else { return }
                try? await offloadReleasedVideo(location) // Not offloaded: it stays downloaded, for the next pass.
            }
        }
    }

    private func recordUse(of location: URL) {
        guard let records, let path = relativePath(of: location) else { return }
        records.recordUse(of: path, at: clock())
    }

    /// The vault's videos a player has open, in this window or another.
    private var openPaths: Set<String> { Set(openVideos.locations.compactMap(relativePath(of:))) }

    /// A video, or a folder of videos, moved or was renamed: Keep Downloaded and the date it was last used follow it.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let records, records.replacePrefix(oldPath, with: newPath) else { return }
        keptPathsVersion += 1
    }

    // MARK: Every video of the vault

    /// The vault's downloaded videos, found off the main thread; none outside a cloud.
    func downloadedVideos() async -> DownloadedVideos {
        guard vaultIsInCloud, let vaultRoot else { return .none }
        return await DownloadedVideos.findInBackground(in: vaultRoot)
    }

    /// The vault's downloaded videos that are kept downloaded, for Settings.
    func keptCount(of downloaded: DownloadedVideos) -> Int {
        guard let records else { return 0 }
        let kept = records.keptPaths
        return downloaded.locations.filter { location in relativePath(of: location).map(kept.contains) ?? false }.count
    }

    /// Offload All Videos: every downloaded video of the vault except those kept downloaded and those a player has open.
    /// With `includingKept`, the red button, kept videos are offloaded too and stop being kept. Returns how many left.
    @discardableResult
    func offloadAll(includingKept: Bool) async -> Int {
        let downloaded = await downloadedVideos()
        let kept = includingKept ? [] : records?.keptPaths ?? []
        if includingKept { records?.keptPaths = []; keptPathsVersion += 1 }
        let open = openPaths
        let chosen = downloaded.locations.filter { location in
            guard let path = relativePath(of: location) else { return false }
            return !kept.contains(path) && !open.contains(path)
        }
        return await offload(chosen)
    }

    /// The pass the delay makes, when the vault opens, when the app comes to the front and every 15 minutes while it is in
    /// front: offloads the videos due (`VideoOffloadPolicy`) and keeps the dates for the next pass.
    @discardableResult
    func offloadDueVideos() async -> Int {
        guard vaultIsInCloud, offloadDelay != .never, let records, let vaultRoot else { return 0 }
        let downloaded = await downloadedVideos()
        // A pass cancelled on the way knows only some of the videos, and would forget when the others were last used.
        guard !Task.isCancelled, self.vaultRoot == vaultRoot else { return 0 }
        let pathsByLocation = downloaded.locations.compactMap { location in relativePath(of: location).map { path in (path, location) } }
        let decision = VideoOffloadPolicy.decide(downloaded: pathsByLocation.map(\.0), kept: records.keptPaths, open: openPaths,
                                                 lastUseDates: records.lastUseDates, delay: offloadDelay, now: clock())
        records.lastUseDates = decision.lastUseDates
        let due = Set(decision.due)
        return await offload(pathsByLocation.filter { path, _ in due.contains(path) }.map(\.1))
    }

    /// How many videos are offloaded at once: the cloud takes minutes to answer each, so one after another a vault of
    /// hundreds of videos would take hours.
    static let videosOffloadedAtOnce = 4

    private func offload(_ locations: [URL]) async -> Int {
        let chosen = locations.filter { location in !locationsBeingOffloaded.contains(location.standardizedFileURL) }
        locationsBeingOffloaded.formUnion(chosen.map(\.standardizedFileURL))
        defer { locationsBeingOffloaded.subtract(chosen.map(\.standardizedFileURL)) }
        var waiting = chosen.makeIterator()
        return await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<Self.videosOffloadedAtOnce {
                guard let location = nextToOffload(of: &waiting) else { break }
                group.addTask { await Self.offloadOrLog(location) }
            }
            var offloaded = 0
            for await wasOffloaded in group {
                if wasOffloaded { offloaded += 1 }
                guard let location = nextToOffload(of: &waiting) else { continue }
                group.addTask { await Self.offloadOrLog(location) }
            }
            return offloaded
        }
    }

    /// The next video the pass still may offload. A pass of many videos takes minutes: one opened, or chosen with Keep
    /// Downloaded, meanwhile stays.
    private func nextToOffload(of waiting: inout IndexingIterator<[URL]>) -> URL? {
        while let location = waiting.next() {
            if mayBeOffloadedByAPass(location) { return location }
        }
        return nil
    }

    /// Whether a pass may offload the video now: no player has it open and it is not kept downloaded.
    func mayBeOffloadedByAPass(_ location: URL) -> Bool {
        guard let path = relativePath(of: location) else { return false }
        return !openPaths.contains(path) && !isKeptDownloaded(location)
    }

    nonisolated private static func offloadOrLog(_ location: URL) async -> Bool {
        do {
            try await EmbeddedMediaDownload.offload(location)
            return true
        } catch {
            // A file the cloud has not finished uploading cannot be offloaded yet; it stays on this device for the next pass.
            log.error("A video could not be offloaded: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}

extension EnvironmentValues {
    @Entry var videoDownloads: VideoDownloads? = nil
}
