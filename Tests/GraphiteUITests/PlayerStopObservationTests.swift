/**
 * File: PlayerStopObservationTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A player's stop is seen even for a recording shorter than a second, and no longer once the
 *              observation stops. The recordings are silent and the players muted (`AudioOutputRoute`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import AVFoundation
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PlayerStopObservationTests: XCTestCase {
    /// The player of a silent recording `seconds` long, made as a note makes it, so muted in a test process.
    private func playbackOfSilence(seconds: Double) throws -> EmbeddedMediaPlayback {
        let folder = try TemporaryVault.make(prefix: "PlayerStop", for: self).root
        let recording = folder.appendingPathComponent("Short.caf")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true))
        let frameCount = AVAudioFrameCount(44_100 * seconds)
        do { // Written out as the file is released.
            let file = try AVAudioFile(forWriting: recording, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
            buffer.frameLength = frameCount
            try file.write(from: buffer)
        }
        let playback = EmbeddedMediaPlayback(location: recording)
        XCTAssertTrue(playback.player.isMuted, "A test run plays nothing aloud")
        return playback
    }

    func testTheEndOfARecordingShorterThanASecondIsSeen() async throws {
        let playback = try playbackOfSilence(seconds: 0.3)
        let player = playback.player
        let observation = PlayerStopObservation()
        let stopped = expectation(description: "The player's stop at the end is seen")
        stopped.assertForOverFulfill = false
        observation.start(on: player) { if player.rate == 0, player.currentTime().seconds > 0.2 { stopped.fulfill() } }
        player.play()
        await fulfillment(of: [stopped], timeout: 5)
        observation.stop()
    }

    func testNoStopIsSeenOnceTheObservationStops() async throws {
        let playback = try playbackOfSilence(seconds: 0.3)
        let player = playback.player
        let observation = PlayerStopObservation()
        let stopped = expectation(description: "No stop is reported after the observation stops")
        stopped.isInverted = true
        observation.start(on: player) { stopped.fulfill() }
        observation.stop()
        player.play()
        await fulfillment(of: [stopped], timeout: 1.5)
        XCTAssertEqual(player.rate, 0, "The recording played to its end")
    }
}
