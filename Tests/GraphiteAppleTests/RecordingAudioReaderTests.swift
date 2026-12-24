/**
 * File: RecordingAudioReaderTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A recording's sound is decoded a buffer at a time in the format asked for, and what cannot be read is told apart.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AVFoundation
import Speech
import XCTest
@testable import GraphiteApple
import GraphiteTestSupport

/// The files are silence or no sound at all, written by the test, and only decoded.
final class RecordingAudioReaderTests: XCTestCase {
    private actor Progress {
        private(set) var parts: [Double] = []
        func add(_ part: Double) { parts.append(part) }
    }

    private static func format(sampleRate: Double) throws -> AVAudioFormat {
        try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true))
    }

    private func writeSilence(seconds: Int, to location: URL) throws {
        let format = try Self.format(sampleRate: 8_000)
        let file = try AVAudioFile(forWriting: location, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(8_000 * seconds)))
        buffer.frameLength = buffer.frameCapacity
        try file.write(from: buffer)
    }

    /// Two seconds of silence, three seconds without any sound, and two seconds of silence again.
    private func writeSilenceWithAGap(in folder: URL) async throws -> URL {
        let silenceLocation = folder.appendingPathComponent("Silence.wav"), location = folder.appendingPathComponent("Gap.mov")
        try writeSilence(seconds: 2, to: silenceLocation)
        let silence = AVURLAsset(url: silenceLocation)
        let silenceTracks = try await silence.loadTracks(withMediaType: .audio)
        let silentTrack = try XCTUnwrap(silenceTracks.first)
        let composition = AVMutableComposition()
        let track = try XCTUnwrap(composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
        let twoSeconds = CMTime(value: 2, timescale: 1), fiveSeconds = CMTime(value: 5, timescale: 1)
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: twoSeconds), of: silentTrack, at: .zero)
        track.insertEmptyTimeRange(CMTimeRange(start: twoSeconds, end: fiveSeconds))
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: twoSeconds), of: silentTrack, at: fiveSeconds)
        let export = try XCTUnwrap(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        try await export.export(to: location, as: .mov)
        return location
    }

    func testTheWholeSoundIsReadInTheFormatAskedFor() async throws {
        let location = try TemporaryVault.make(prefix: "RecordingAudioReader", for: self).root.appendingPathComponent("Talk.wav")
        try writeSilence(seconds: 20, to: location)
        let progress = Progress()
        let reader = try await RecordingAudioReader(recording: location, format: try Self.format(sampleRate: 16_000)) { part in
            Task { await progress.add(part) }
        }
        var frameCount = 0, bufferCount = 0
        while let input = await reader.next() {
            XCTAssertEqual(input.buffer.format.sampleRate, 16_000)
            XCTAssertNil(input.bufferStartTime, "Each buffer follows the one before it.")
            frameCount += Int(input.buffer.frameLength)
            bufferCount += 1
        }
        XCTAssertEqual(Double(frameCount) / 16_000, 20, accuracy: 0.05)
        XCTAssertGreaterThan(bufferCount, 1, "It is not read at once.")
        let hasFailed = await reader.hasFailed
        XCTAssertFalse(hasFailed)
        try await waitUntil("the progress is told") { await progress.parts.contains { part in part > 0.5 } }
        let parts = await progress.parts
        XCTAssertEqual(Set(parts).count, parts.count, "Each percent is told once.")
        XCTAssertTrue(parts.allSatisfy { part in part > 0 && part < 1 })
    }

    /// Without the time after a gap the words behind it would be linked to a time too early.
    func testABufferAfterAGapSaysWhenItStarts() {
        var timeline = RecordedSoundTimeline()
        XCTAssertEqual(timeline.startAfterGap(ofBufferAt: 0.4, lasting: 0.5), 0.4, "The sound starts after the picture.")
        XCTAssertNil(timeline.startAfterGap(ofBufferAt: 0.9001, lasting: 0.5), "Rounding is no gap.")
        XCTAssertNil(timeline.startAfterGap(ofBufferAt: 1.3999, lasting: 0.5), "A buffer never starts before the last one ends.")
        XCTAssertEqual(timeline.startAfterGap(ofBufferAt: 5, lasting: 0.5), 5)
        XCTAssertNil(timeline.startAfterGap(ofBufferAt: .nan, lasting: 0.5), "Without a time it follows.")
        XCTAssertEqual(timeline.end, 6, accuracy: 0.001)
    }

    func testTheBuffersKeepTheirOrderAndTheirTimeAcrossAGap() async throws {
        let location = try await writeSilenceWithAGap(in: try TemporaryVault.make(prefix: "RecordingAudioReader", for: self).root)
        let reader = try await RecordingAudioReader(recording: location, format: try Self.format(sampleRate: 16_000)) { _ in }
        var endSeconds = 0.0
        while let input = await reader.next() {
            if let start = input.bufferStartTime?.seconds {
                XCTAssertGreaterThan(start, endSeconds, "No buffer starts before the one before it ends.")
                endSeconds = start
            }
            endSeconds += Double(input.buffer.frameLength) / 16_000
        }
        XCTAssertEqual(endSeconds, 7, accuracy: 0.1)
    }

    func testAFileThatIsNoRecordingIsUnreadable() async throws {
        let location = try TemporaryVault.make(prefix: "RecordingAudioReader", for: self).root.appendingPathComponent("Talk.m4a")
        try Data("Not a recording.".utf8).write(to: location)
        do {
            _ = try await RecordingAudioReader(recording: location, format: try Self.format(sampleRate: 16_000)) { _ in }
            XCTFail("It was opened.")
        } catch {
            XCTAssertEqual(error as? RecordingTranscribingError, .recordingUnreadable)
        }
    }
}
