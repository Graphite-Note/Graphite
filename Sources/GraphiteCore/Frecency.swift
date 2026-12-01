/**
 * File: Frecency.swift
 * --------------------
 * Layer: Core
 * Description: How often and how lately something was used as one number that fades with a half-life, so a list can be
 *              ranked by use without a log of every use. The quick switcher and the command palette rank by it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// Frequency and recency together, as the emoji keyboard keeps them: each use adds one to a key's score, and a score halves
/// for every `halfLife` that passes, so a key used often and lately outranks one used once long ago, and a key left alone
/// fades out. It stores one score and one date per key, not a list of uses, and drops the keys that faded below
/// `forgettingThreshold` or that are the least used beyond `maximumKeyCount`.
///
/// Pure: the clock is the `date` of each call. Storing it is the caller's (`FrecencyStore`).
public struct Frecency: Codable, Equatable, Sendable {
    /// What is remembered of one key: its score as of `lastUsed`.
    public struct Entry: Codable, Equatable, Sendable {
        public var score: Double
        public var lastUsed: Date
    }

    /// How long a score takes to halve, in seconds. A week suits notes, which are opened for days at a time.
    public let halfLife: TimeInterval
    public private(set) var entries: [String: Entry]

    /// The most keys kept; the ones with the lowest scores go first.
    public static let maximumKeyCount = 300
    /// A key whose score fell below this has faded and is forgotten.
    public static let forgettingThreshold = 0.05
    public static let weekInSeconds: TimeInterval = 7 * 24 * 3_600

    public init(halfLife: TimeInterval = Frecency.weekInSeconds, entries: [String: Entry] = [:]) {
        self.halfLife = max(halfLife, 1)
        self.entries = entries
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// The score of `key` at `date`: what its entry had, halved once per half-life since. Zero for a key never used.
    public func score(of key: String, at date: Date) -> Double {
        guard let entry = entries[key] else { return 0 }
        let secondsSinceUse = max(date.timeIntervalSince(entry.lastUsed), 0)
        return entry.score * pow(0.5, secondsSinceUse / halfLife)
    }

    /// Counts one use of `key` at `date`: its faded score plus one.
    public mutating func record(_ key: String, at date: Date) {
        entries[key] = Entry(score: score(of: key, at: date) + 1, lastUsed: max(date, entries[key]?.lastUsed ?? date))
        prune(at: date)
    }

    /// What a ranking adds to a match for `key`: `pointsPerDoubling` for the first use and for each doubling of the score
    /// after it, up to `ceiling`, so a note opened daily leads a slightly better match of a note opened once, and no
    /// amount of use makes a poor match beat a good one.
    public func boost(of key: String, at date: Date, pointsPerDoubling: Double = 2, ceiling: Double = 6) -> Double {
        let keyScore = score(of: key, at: date)
        guard keyScore > 0 else { return 0 }
        return min(pointsPerDoubling * log2(1 + keyScore), ceiling)
    }

    /// `keys` ordered by score, highest first; keys with equal scores (the ones never used above all) keep their order.
    public func ordered(_ keys: [String], at date: Date) -> [String] {
        let scored = keys.enumerated().map { position, key in (position: position, key: key, score: score(of: key, at: date)) }
        return scored.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            return left.position < right.position
        }.map(\.key)
    }

    /// Moves what was kept for `oldKey` to `newKey`, as a renamed note keeps its use; a key that began with `oldKey + "/"`
    /// (a folder renamed) follows it. Scores already under `newKey` add up.
    public mutating func rename(_ oldKey: String, to newKey: String) {
        guard oldKey != newKey else { return }
        for (key, entry) in entries where key == oldKey || key.hasPrefix(oldKey + "/") {
            let renamedKey = newKey + key.dropFirst(oldKey.count)
            entries[key] = nil
            if let existing = entries[renamedKey] {
                entries[renamedKey] = Entry(score: existing.score + entry.score, lastUsed: max(existing.lastUsed, entry.lastUsed))
            } else {
                entries[renamedKey] = entry
            }
        }
    }

    /// Forgets `key` and what lies inside it, as for a deleted note or folder.
    public mutating func remove(_ key: String) {
        for storedKey in entries.keys where storedKey == key || storedKey.hasPrefix(key + "/") { entries[storedKey] = nil }
    }

    private mutating func prune(at date: Date) {
        guard entries.count > 1 else { return }
        for (key, entry) in entries where score(of: key, at: date) < Self.forgettingThreshold && entry.lastUsed < date {
            entries[key] = nil
        }
        guard entries.count > Self.maximumKeyCount else { return }
        let keptKeys = entries.keys.sorted { left, right in
            let leftScore = score(of: left, at: date), rightScore = score(of: right, at: date)
            return leftScore != rightScore ? leftScore > rightScore : left < right
        }.prefix(Self.maximumKeyCount)
        entries = entries.filter { key, _ in keptKeys.contains(key) }
    }
}
