/**
 * File: FakeInkReplay.swift
 * -------------------------
 * Layer: Tests
 * Description: A recording without sound and a display that notes what a replay asks of it, for tests of the replay.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
@testable import GraphiteUI

/// A recording a test moves by hand; nothing is heard and no file is opened.
@MainActor
final class SilentReplayAudio: InkReplayAudio {
    var currentSeconds = 0.0
    private(set) var isPlaying = false
    private(set) var speeds: [Double] = []
    let length: Double?

    init(length: Double?) { self.length = length }

    func play(atSpeed speed: Double) {
        isPlaying = true
        speeds.append(speed)
    }

    func pause() { isPlaying = false }
    func seek(to seconds: Double) { currentSeconds = seconds }
    func loadLength() async -> Double? { length }

    /// As at the recording's end.
    func end() {
        currentSeconds = length ?? 0
        isPlaying = false
    }
}

@MainActor
final class NotedReplayDisplay: InkReplayDisplay {
    private(set) var shownSeconds: [Double] = []
    private(set) var followedPages: [Int] = []
    private(set) var hasStopped = false
    let actions: InkReplayDisplayActions

    init(actions: InkReplayDisplayActions) { self.actions = actions }

    func show(seconds: Double) { shownSeconds.append(seconds) }
    func bringIntoView(pageAt pageIndex: Int) { followedPages.append(pageIndex) }
    func stop() { hasStopped = true }
}
