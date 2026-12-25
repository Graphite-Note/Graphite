/**
 * File: VideoDownloadRecords.swift
 * --------------------------------
 * Layer: UI
 * Description: What this device keeps about the videos of its vaults, in its own defaults and never in a vault: the
 *              offload delay chosen in Settings, which videos are kept downloaded, and when each video was last
 *              downloaded or played. Also the walk that finds a vault's videos on this device.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// The device's records of one vault's videos, by path in the vault, in the device's defaults: the offload delay is one
/// for the whole device, the kept videos and the dates of last use are per vault.
struct VideoDownloadRecords {
    let defaults: UserDefaults
    let vaultIdentifier: UUID

    static let offloadDelayKey = "GraphiteVideoOffloadDelay"
    static func keptDownloadsKey(for vaultIdentifier: UUID) -> String { "GraphiteKeptVideoDownloads-\(vaultIdentifier.uuidString)" }
    static func lastUseDatesKey(for vaultIdentifier: UUID) -> String { "GraphiteVideoLastUseDates-\(vaultIdentifier.uuidString)" }

    /// The delay chosen on this device; nil before one was chosen or carried over (`Never` is then used).
    static func chosenOffloadDelay(in defaults: UserDefaults) -> VideoOffloadDelay? {
        defaults.string(forKey: offloadDelayKey).flatMap(VideoOffloadDelay.init(rawValue:))
    }

    static func setOffloadDelay(_ delay: VideoOffloadDelay, in defaults: UserDefaults) {
        defaults.set(delay.rawValue, forKey: offloadDelayKey)
    }

    /// The videos chosen with Keep Downloaded, which only the red Offload All, Including Kept and a video's own Offload
    /// offload.
    var keptPaths: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.keptDownloadsKey(for: vaultIdentifier)) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: Self.keptDownloadsKey(for: vaultIdentifier)) }
    }

    /// When each downloaded video was last downloaded or played, as seconds since 1970 in the defaults.
    var lastUseDates: [String: Date] {
        get {
            let stored = defaults.dictionary(forKey: Self.lastUseDatesKey(for: vaultIdentifier)) as? [String: Double] ?? [:] // Unreadable: none known.
            return stored.mapValues { secondsSince1970 in Date(timeIntervalSince1970: secondsSince1970) }
        }
        nonmutating set {
            defaults.set(newValue.mapValues(\.timeIntervalSince1970), forKey: Self.lastUseDatesKey(for: vaultIdentifier))
        }
    }

    /// Follows a file or folder that moved from `oldPath` to `newPath`. Returns whether a record changed.
    func replacePrefix(_ oldPath: VaultPath, with newPath: VaultPath) -> Bool {
        func moved(_ path: String) -> String {
            if path == oldPath.rawValue { return newPath.rawValue }
            guard path.hasPrefix(oldPath.rawValue + "/") else { return path }
            return newPath.rawValue + path.dropFirst(oldPath.rawValue.count)
        }
        let kept = keptPaths, dates = lastUseDates
        let movedKept = Set(kept.map(moved))
        // A record of a file the moved one replaced goes with that file: the later date is the one in use.
        let movedDates = Dictionary(dates.map { path, date in (moved(path), date) }, uniquingKeysWith: max)
        if movedKept != kept { keptPaths = movedKept }
        if movedDates != dates { lastUseDates = movedDates }
        return movedKept != kept || movedDates != dates
    }

    func recordUse(of path: String, at date: Date) {
        var dates = lastUseDates
        dates[path] = date
        lastUseDates = dates
    }
}

/// A vault's videos whose contents are on this device: how many, and the space they take.
struct DownloadedVideos: Equatable, Sendable {
    var locations: [URL]
    var byteCount: Int64

    static let none = DownloadedVideos(locations: [], byteCount: 0)

    /// Walks the vault for videos whose contents are on this device, skipping hidden folders such as `.obsidian` and
    /// `.trash`. Stops early once the task running it is cancelled, and has then found only some of them.
    ///
    /// Only the videos are asked about: the cloud's own process answers for the download state, file by file. Asking for it
    /// of everything the walk passes was the longest work of the Mac app in samples taken beside a sync (#544).
    static func find(in root: URL, byteCountOnDevice: (URL) -> Int64? = DownloadedVideos.byteCountOnDevice(of:)) -> DownloadedVideos {
        // Whether an item is a folder is read with the listing itself, not from the cloud.
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                              options: [.skipsHiddenFiles]) else {
            return .none
        }
        var found = DownloadedVideos.none
        while !Task.isCancelled, let location = enumerator.nextObject() as? URL {
            // Only a folder with an extension can be a package, so no other item is asked twice.
            if !location.pathExtension.isEmpty, (try? location.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, // Gone: skipped.
               ClosedPackage.isAt(location) { enumerator.skipDescendants() }
            guard DocumentKind.videoFileExtensions.contains(location.pathExtension.lowercased()),
                  let byteCount = byteCountOnDevice(location) else { continue }
            found.locations.append(location)
            found.byteCount += byteCount
        }
        return found
    }

    /// The same walk away from the main thread, as urgent as what asks for it: a pass nobody waits for stays in the
    /// background, and ends when the app leaves the front.
    @concurrent
    static func findInBackground(in root: URL) async -> DownloadedVideos { find(in: root) }

    /// The space a file in a cloud takes on this device; nil when its contents are not here, or no cloud keeps it: a file
    /// outside a cloud has no download status.
    static func byteCountOnDevice(of location: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let values = try? location.resourceValues(forKeys: keys), values.isRegularFile == true, // Unreadable: not counted.
              let status = values.ubiquitousItemDownloadingStatus, status != .notDownloaded else { return nil }
        return Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
    }
}
