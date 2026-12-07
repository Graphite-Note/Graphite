/**
 * File: EmbeddedVideoDownloads.swift
 * ----------------------------------
 * Layer: UI
 * Description: The videos of an iCloud vault on this device: downloading one without playing it, giving a download back
 *              to iCloud without deleting the file, the vault's "Keep Videos in iCloud" setting, which videos were
 *              downloaded by hand, and giving back every video download of the vault at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import Foundation
import OSLog
import SwiftUI
import GraphiteCore

extension EmbeddedMediaDownload {
    /// Whether the file is kept by iCloud, so it can be downloaded and its download given back. A file outside iCloud is not.
    static func isInICloud(_ location: URL) -> Bool {
        var currentLocation = location
        currentLocation.removeAllCachedResourceValues()
        return (try? currentLocation.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem ?? false // Unknown: not in iCloud.
    }

    /// Where iCloud's answers are waited for: on a Mac it answered one to three minutes after asking (2026-12-07), too long
    /// to hold a thread of Swift's cooperative pool.
    private static let givingBackQueue = DispatchQueue(label: "com.graphite.study.video-give-back", qos: .userInitiated, attributes: .concurrent)

    /// Gives the file's download back to iCloud: the file stays in the vault and in iCloud, and only its contents leave this
    /// device until it is downloaded again. Never deletes it. Nothing watches the file while iCloud answers, as a file
    /// presenter on it made iCloud refuse to give it back. Throws when iCloud refuses, as for a file it has not finished
    /// uploading.
    static func giveBack(_ location: URL) async throws {
        try await withCheckedThrowingContinuation { (answer: CheckedContinuation<Void, any Error>) in
            givingBackQueue.async {
                answer.resume(with: Result { try FileManager.default.evictUbiquitousItem(at: location) })
            }
        }
    }
}

/// The videos of the open vault on this device, for its video embeds and Settings › Files and Links › Videos. Downloads are
/// a device's own, so which videos were downloaded by hand is kept in this device's defaults, by path in the vault; the
/// vault's "Keep Videos in iCloud" is its `MediaSettings`, which every device follows.
@MainActor @Observable
final class VideoDownloads {
    nonisolated private static let log = Logger(subsystem: "com.graphite.study", category: "EmbeddedMedia")

    /// The open vault's folder, while one is open.
    private(set) var vaultRoot: URL?
    /// Whether the open vault's folder is in iCloud: only then can its videos be downloaded or given back.
    private(set) var vaultIsInICloud = false
    /// The vault's setting: videos stay in iCloud until downloaded by hand.
    private(set) var keepsVideosInICloud = false
    @ObservationIgnored private var vaultIdentifier: UUID?
    @ObservationIgnored private var defaults: UserDefaults?
    /// The players that have a video open now: their files are left when every download is given back.
    @ObservationIgnored private let livePlaybacks = NSHashTable<EmbeddedMediaPlayback>.weakObjects()

    static func keptDownloadsKey(for vaultIdentifier: UUID) -> String { "GraphiteKeptVideoDownloads-\(vaultIdentifier.uuidString)" }

    /// Takes the vault that opened, or the settings read again.
    func useVault(root: URL?, identifier: UUID?, settings: MediaSettings, defaults: UserDefaults) {
        vaultRoot = root; vaultIdentifier = identifier; self.defaults = defaults
        vaultIsInICloud = root.map(EmbeddedMediaDownload.isInICloud) ?? false
        keepsVideosInICloud = settings.keepsVideosInICloud
    }

    /// Records the vault's setting once it is saved.
    func settingsSaved(_ settings: MediaSettings) {
        keepsVideosInICloud = settings.keepsVideosInICloud
    }

    // MARK: Downloaded by hand

    private var keptRelativePaths: Set<String> {
        get {
            guard let vaultIdentifier, let defaults else { return [] }
            return Set(defaults.stringArray(forKey: Self.keptDownloadsKey(for: vaultIdentifier)) ?? [])
        }
        set {
            guard let vaultIdentifier, let defaults else { return }
            defaults.set(newValue.sorted(), forKey: Self.keptDownloadsKey(for: vaultIdentifier))
        }
    }

    /// The video's path in the vault, which names it in the list of downloads kept by hand; nil outside the vault.
    private func relativePath(of location: URL) -> String? {
        guard let vaultRoot else { return nil }
        let rootPath = vaultRoot.standardizedFileURL.path
        let path = location.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }

    /// Whether the video was downloaded with Download, so the vault's setting leaves its download on this device.
    func isKept(_ location: URL) -> Bool {
        relativePath(of: location).map(keptRelativePaths.contains) ?? false
    }

    // MARK: One video

    /// Downloads the video without playing it, and keeps it on this device.
    func download(_ location: URL) async {
        if let relativePath = relativePath(of: location) { keptRelativePaths.insert(relativePath) }
        await EmbeddedMediaDownload.makeLocal(location)
    }

    /// Gives the video's download back to iCloud. The file stays in the vault and in iCloud.
    func removeDownload(_ location: URL) async throws {
        if let relativePath = relativePath(of: location) { keptRelativePaths.remove(relativePath) }
        try await EmbeddedMediaDownload.giveBack(location)
    }

    /// Whether a video Play downloads from iCloud is given back once its player is let go: the vault keeps its videos in
    /// iCloud, and this one was not downloaded by hand.
    func givesBackAfterPlaying(_ location: URL) -> Bool {
        keepsVideosInICloud && !isKept(location)
    }

    /// Notes a player that has its video open, whose file is left when every download is given back.
    func register(_ playback: EmbeddedMediaPlayback) {
        livePlaybacks.add(playback)
    }

    private var openLocations: Set<URL> {
        Set(livePlaybacks.allObjects.map { playback in playback.location.standardizedFileURL })
    }

    // MARK: Every video of the vault

    /// The vault's videos on this device: how many, and the space they take.
    struct DownloadedVideos: Equatable, Sendable {
        var locations: [URL]
        var byteCount: Int64
    }

    /// The vault's downloaded videos, found off the main thread; none outside iCloud.
    func downloadedVideos() async -> DownloadedVideos {
        guard vaultIsInICloud, let vaultRoot else { return DownloadedVideos(locations: [], byteCount: 0) }
        return await Task.detached(priority: .userInitiated) { Self.findDownloadedVideos(in: vaultRoot) }.value
    }

    /// Gives back the download of every video of the vault, except those a player has open, and forgets which were
    /// downloaded by hand. Returns how many were given back.
    @discardableResult
    func removeAllDownloads() async -> Int {
        let downloaded = await downloadedVideos()
        keptRelativePaths = []
        return await giveBack(downloaded.locations)
    }

    /// The pass made when the vault opens while it keeps its videos in iCloud: iCloud may have downloaded videos by
    /// itself, as a Mac does with the files it syncs. Videos downloaded by hand and videos a player has open stay.
    @discardableResult
    func giveBackDownloadsNotKept() async -> Int {
        guard keepsVideosInICloud, vaultIsInICloud else { return 0 }
        let kept = keptRelativePaths
        let downloaded = await downloadedVideos()
        let notKept = downloaded.locations.filter { location in !(relativePath(of: location).map(kept.contains) ?? false) }
        return await giveBack(notKept)
    }

    /// How many videos are given back at once: iCloud takes minutes to answer each, so one after another a vault of
    /// hundreds of videos would take hours.
    static let videosGivenBackAtOnce = 4

    private func giveBack(_ locations: [URL]) async -> Int {
        let open = openLocations
        var waiting = locations.filter { location in !open.contains(location.standardizedFileURL) }.makeIterator()
        return await withTaskGroup(of: Bool.self) { group in
            func giveBackNext() {
                guard let location = waiting.next() else { return }
                group.addTask { await Self.giveBackOrLog(location) }
            }
            for _ in 0..<Self.videosGivenBackAtOnce { giveBackNext() }
            var givenBack = 0
            for await wasGivenBack in group {
                if wasGivenBack { givenBack += 1 }
                giveBackNext()
            }
            return givenBack
        }
    }

    nonisolated private static func giveBackOrLog(_ location: URL) async -> Bool {
        do {
            try await EmbeddedMediaDownload.giveBack(location)
            return true
        } catch {
            // A file iCloud has not finished uploading cannot be given back yet; it stays on this device.
            log.error("A video's download could not be given back to iCloud: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Walks the vault for videos whose contents are on this device, skipping hidden folders such as `.obsidian` and `.trash`.
    nonisolated static func findDownloadedVideos(in root: URL) -> DownloadedVideos {
        let keys: [URLResourceKey] = [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return DownloadedVideos(locations: [], byteCount: 0)
        }
        var locations: [URL] = []
        var byteCount: Int64 = 0
        for case let location as URL in enumerator {
            guard DocumentKind.videoFileExtensions.contains(location.pathExtension.lowercased()),
                  let values = try? location.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, // Unreadable: skipped.
                  let status = values.ubiquitousItemDownloadingStatus, status != .notDownloaded else { continue } // Outside iCloud: skipped.
            locations.append(location)
            byteCount += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return DownloadedVideos(locations: locations, byteCount: byteCount)
    }
}

extension EnvironmentValues {
    @Entry var videoDownloads: VideoDownloads? = nil
}
