/**
 * File: VideoDownloadRecords.swift
 * --------------------------------
 * Layer: UI
 * Description: What this device keeps about the videos of its vaults, in its own defaults and never in a vault: the
 *              offload delay chosen in Settings, which videos are kept downloaded, and when each video was last
 *              downloaded or played. Also the walk that finds a vault's videos on this device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 08/12/2026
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
    /// `.trash`. A file outside a cloud has no download status and is never counted.
    static func find(in root: URL) -> DownloadedVideos {
        let keys: [URLResourceKey] = [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return .none
        }
        var found = DownloadedVideos.none
        for case let location as URL in enumerator {
            guard DocumentKind.videoFileExtensions.contains(location.pathExtension.lowercased()),
                  let values = try? location.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, // Unreadable: skipped.
                  let status = values.ubiquitousItemDownloadingStatus, status != .notDownloaded else { continue } // Outside a cloud: skipped.
            found.locations.append(location)
            found.byteCount += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return found
    }
}
