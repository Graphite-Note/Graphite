/**
 * File: QuickSwitcherHeadingMatch.swift
 * -------------------------------------
 * Layer: Core
 * Description: A heading of a note that the quick switcher's typed words matched.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// A heading of a note that the quick switcher's text matched.
public struct QuickSwitcherHeadingMatch: Identifiable, Sendable, Equatable {
    public let path: VaultPath
    public let heading: String
    public let score: Double
    /// Matched characters of `heading`, as UTF-16 offsets; empty where the words match out of order.
    public let matchedRanges: [Range<Int>]
    public var id: String { path.rawValue + "#" + heading }

    public init(path: VaultPath, heading: String, score: Double, matchedRanges: [Range<Int>]) {
        self.path = path
        self.heading = heading
        self.score = score
        self.matchedRanges = matchedRanges
    }
}
