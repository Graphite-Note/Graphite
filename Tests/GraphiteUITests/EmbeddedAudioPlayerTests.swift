/**
 * File: EmbeddedAudioPlayerTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: An embedded recording's player reads the recording's length, takes a file AVFoundation cannot play
 *              for one it cannot play instead of showing a player that stays at 0:00, and hears its player stop,
 *              so its button turns back to Play when a recording ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import AVFoundation
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

final class EmbeddedAudioPlayerTests: XCTestCase {
    func testARecordingsLengthIsReadAndAFileThatIsNotAudioIsUnplayable() async throws {
        let folder = try TemporaryVault.make(prefix: "AudioPlayer", for: self).root
        let recording = folder.appendingPathComponent("Recording.caf")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true))
        do { // Two seconds of silence, written out as the file is released.
            let file = try AVAudioFile(forWriting: recording, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200))
            buffer.frameLength = 88_200
            try file.write(from: buffer)
        }
        let readDuration = await EmbeddedAudioPlayer.playableDuration(of: AVURLAsset(url: recording))
        XCTAssertEqual(try XCTUnwrap(readDuration), 2, accuracy: 0.05)
        XCTAssertFalse(EmbeddedMediaDownload.isNotDownloaded(recording), "A file outside iCloud is played without a download")

        let damaged = folder.appendingPathComponent("Damaged.m4a")
        try Data((0..<4_000).map { index in UInt8(truncatingIfNeeded: index &* 37) }).write(to: damaged)
        let damagedDuration = await EmbeddedAudioPlayer.playableDuration(of: AVURLAsset(url: damaged))
        XCTAssertNil(damagedDuration, "A file that is not audio cannot be played")
        let missingDuration = await EmbeddedAudioPlayer.playableDuration(of: AVURLAsset(url: folder.appendingPathComponent("Missing.m4a")))
        XCTAssertNil(missingDuration)
        let noAssetDuration = await EmbeddedAudioPlayer.playableDuration(of: nil)
        XCTAssertNil(noAssetDuration)
    }

    /// HUNT-439: the button kept showing Pause after a recording ended, as it read the player's status through
    /// Combine's `publisher(for:).values`, which handed over the first status only. The note's own player, muted on a
    /// test run, given a file that is not there, starts and stops as one playing a recording does, and nothing is heard.
    @MainActor
    func testThePlayersStatusChangesTellThatItStartedAndThenStopped() async {
        let nothingToPlay = URL(fileURLWithPath: "/\(UUID().uuidString)/recording.m4a")
        let playback = EmbeddedMediaPlayback(location: nothingToPlay)
        let player = playback.player
        XCTAssertTrue(player.isMuted)
        let firstStatusRead = expectation(description: "The present status is told")
        let startReported = expectation(description: "The start is told")
        let stopReported = expectation(description: "The stop after the start is told")
        let statusReader = Task { @MainActor in
            var hasStarted = false
            var hasReadAStatus = false
            for await status in EmbeddedAudioPlayer.playStatusChanges(of: player) {
                if !hasReadAStatus { hasReadAStatus = true; firstStatusRead.fulfill() }
                if status != .paused, !hasStarted {
                    hasStarted = true
                    startReported.fulfill()
                } else if status == .paused, hasStarted {
                    stopReported.fulfill()
                }
            }
        }
        await fulfillment(of: [firstStatusRead], timeout: 5)
        player.play()
        await fulfillment(of: [startReported], timeout: 5)
        player.pause()
        await fulfillment(of: [stopReported], timeout: 5)
        // The stream ends with the task that reads it, as the player's row goes, and lets go of its observation.
        statusReader.cancel()
        await statusReader.value
    }
}
