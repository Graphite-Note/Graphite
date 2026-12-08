/**
 * File: VideoOffloading.swift
 * ---------------------------
 * Layer: Core
 * Description: When this device offloads the videos of a vault kept in a cloud: the delay chosen in Settings, and which
 *              downloaded videos are due, given the ones kept downloaded, the ones open in a player and when each was
 *              last downloaded or played.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 08/12/2026
 */

import Foundation

/// How long a video downloaded or played on this device stays downloaded before it is offloaded: its contents leave the
/// device, and the file stays in the vault and in the cloud. A setting of the device, for every vault on it.
public enum VideoOffloadDelay: String, CaseIterable, Identifiable, Sendable {
    case never
    /// Offloaded once its player is let go, as when its note closes.
    case whenNoteCloses
    case afterOneHour
    case afterOneDay
    case afterOneWeek

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .never: "Never"
        case .whenNoteCloses: "When Its Note Closes"
        case .afterOneHour: "After 1 Hour"
        case .afterOneDay: "After 1 Day"
        case .afterOneWeek: "After 1 Week"
        }
    }

    /// The time a video stays after it was last downloaded or played; nil for Never.
    public var seconds: TimeInterval? {
        switch self {
        case .never: nil
        case .whenNoteCloses: 0
        case .afterOneHour: 60 * 60
        case .afterOneDay: 24 * 60 * 60
        case .afterOneWeek: 7 * 24 * 60 * 60
        }
    }
}

/// Which downloaded videos of a vault are offloaded now. Paths are the videos' paths in the vault.
public enum VideoOffloadPolicy {
    public struct Decision: Equatable, Sendable {
        /// The videos to offload now.
        public var due: [String]
        /// When each video still downloaded was last downloaded or played, to keep for the next pass: a video seen for the
        /// first time is counted from now, and videos no longer downloaded are forgotten.
        public var lastUseDates: [String: Date]
    }

    /// The videos due among `downloaded`: neither kept downloaded nor open in a player, and last used at least the delay
    /// ago. A video downloaded without Graphite knowing when, as iCloud does by itself, counts from the pass that first sees
    /// it, except with When Its Note Closes, which offloads it at once.
    public static func decide(downloaded: [String], kept: Set<String>, open: Set<String>, lastUseDates: [String: Date],
                              delay: VideoOffloadDelay, now: Date) -> Decision {
        var keptDates: [String: Date] = [:]
        var due: [String] = []
        for path in downloaded {
            let lastUse = lastUseDates[path]
            keptDates[path] = lastUse ?? now
            guard let delaySeconds = delay.seconds, !kept.contains(path), !open.contains(path) else { continue }
            if delaySeconds == 0 || (lastUse.map { lastUse in now.timeIntervalSince(lastUse) >= delaySeconds } ?? false) {
                due.append(path)
                keptDates[path] = nil
            }
        }
        return Decision(due: due, lastUseDates: keptDates)
    }
}
