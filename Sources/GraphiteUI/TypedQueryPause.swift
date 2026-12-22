/**
 * File: TypedQueryPause.swift
 * ---------------------------
 * Layer: UI
 * Description: How long a search waits for the typing to pause: not at all for the first letters after a rest.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The wait before a typed query is looked up. The first change after a rest is looked up at once, so an answer shows
/// with the first letter; the changes that follow it faster than `pause` wait that long, so a word typed quickly is looked
/// up once more at its end and not at every letter.
struct TypedQueryPause {
    let pause: Duration
    private var lastChange: Duration?

    init(_ pause: Duration) { self.pause = pause }

    /// Call at each change of the query, with the clock's reading; returns how long to wait before looking it up.
    mutating func delayAfterChange(at now: Duration) -> Duration {
        defer { lastChange = now }
        guard let lastChange, now - lastChange < pause else { return .zero }
        return pause
    }
}
