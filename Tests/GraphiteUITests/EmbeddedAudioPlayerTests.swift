/**
 * File: EmbeddedAudioPlayerTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: An embedded recording's player reads the recording's length, and takes a file AVFoundation cannot play
 *              for one it cannot play instead of showing a player that stays at 0:00.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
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
}
