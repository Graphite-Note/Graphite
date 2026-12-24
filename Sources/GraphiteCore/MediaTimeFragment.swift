/**
 * File: MediaTimeFragment.swift
 * -----------------------------
 * Layer: Core
 * Description: The time in a link to a recording or a video, such as the 83 seconds of Lecture.m4a#t=83.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A time in a recording or a video, as the fragment of a link names it: `#t=83`, the form Obsidian and web browsers read.
public struct MediaTimeFragment: Equatable, Sendable {
    /// Whole seconds from the start, never negative.
    public let seconds: Int

    /// A time as recognized or measured; the seconds are cut, so a link never starts after the words it names.
    public init(seconds: Double) {
        self.seconds = seconds.isFinite && seconds > 0 ? Int(min(seconds, Self.longestSeconds)) : 0
    }

    /// A fragment as a link holds it, without its `#`: `t=83`, `t=83.5`, `t=1:23` or `t=1:02:03`, and the start of a span
    /// such as `t=83,90`. Nil for anything else, a heading included.
    public init?(fragment: String) {
        guard fragment.lowercased().hasPrefix("t=") else { return nil }
        var time = fragment.dropFirst(2)
        if time.lowercased().hasPrefix("npt:") { time = time.dropFirst(4) }
        guard let start = time.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first else { return nil }
        let units = start.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(units.count) else { return nil }
        var total = 0.0
        for unit in units {
            guard let first = unit.first, first.isASCII, first.isNumber, let value = Double(unit), value.isFinite else { return nil }
            total = total * 60 + value
        }
        self.init(seconds: total)
    }

    /// Above any recording's length, and well inside what a player's time can hold.
    private static let longestSeconds = 1_000_000_000.0

    /// What follows the `#` of a link: `t=83`.
    public var text: String { "t=\(seconds)" }

    /// The time as a clock shows it: `1:23`, or `1:02:03` from an hour on.
    public var clockText: String {
        let hours = seconds / 3_600, minutes = seconds / 60 % 60, remainder = seconds % 60
        if hours > 0 { return "\(hours):" + Self.twoDigits(minutes) + ":" + Self.twoDigits(remainder) }
        return "\(minutes):" + Self.twoDigits(remainder)
    }

    private static func twoDigits(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
}
