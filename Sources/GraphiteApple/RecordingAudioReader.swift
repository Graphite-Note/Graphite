/**
 * File: RecordingAudioReader.swift
 * --------------------------------
 * Layer: Apple
 * Description: Reads a recording's sound a buffer at a time, in the format the speech model takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AVFoundation
import Speech

/// The sound of a recording or a video, decoded a buffer at a time as the speech model asks for it, so a long recording is
/// never in memory at once.
actor RecordingAudioReader {
    private let reader: AVAssetReader
    private let output: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>
    private let format: AVAudioFormat
    private let durationSeconds: Double
    private let reportProgress: @Sendable (Double) -> Void
    private var reportedPercent = 0
    private var timeline = RecordedSoundTimeline()
    /// Whether reading stopped before the end of the sound.
    private(set) var hasFailed = false

    init(recording: URL, format: sending AVAudioFormat, reportProgress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: recording)
        let tracks: [AVAssetTrack]
        let duration: CMTime
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            duration = try await asset.load(.duration)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RecordingTranscribingError.recordingUnreadable
        }
        guard let track = tracks.first else { throw RecordingTranscribingError.noAudio }
        guard let reader = try? AVAssetReader(asset: asset) else { throw RecordingTranscribingError.recordingUnreadable } // The reason says no more.
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: format.settings)
        guard reader.canAdd(trackOutput) else { throw RecordingTranscribingError.recordingUnreadable }
        output = reader.outputProvider(for: trackOutput)
        do { try reader.start() } catch { throw RecordingTranscribingError.recordingUnreadable }
        self.reader = reader
        self.format = format
        self.durationSeconds = duration.seconds.isFinite ? duration.seconds : 0
        self.reportProgress = reportProgress
    }

    /// The next buffer, or nil at the end of the sound and when it cannot be read further (`hasFailed`).
    func next() async -> AnalyzerInput? {
        do {
            while let sampleBuffer = try await output.next() {
                guard let buffer = pcmBuffer(of: sampleBuffer) else { continue }
                let time = sampleBuffer.presentationTimeStamp.seconds
                report(time)
                let startAfterGap = timeline.startAfterGap(ofBufferAt: time, lasting: Double(buffer.frameLength) / format.sampleRate)
                return AnalyzerInput(buffer: buffer, bufferStartTime: startAfterGap.map { start in
                    CMTime(seconds: start, preferredTimescale: CMTimeScale(format.sampleRate))
                })
            }
        } catch {
            hasFailed = !(error is CancellationError)
        }
        return nil
    }

    func stop() {
        if reader.status == .reading { reader.cancelReading() }
    }

    private func pcmBuffer(of sampleBuffer: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) -> AVAudioPCMBuffer? {
        let frameCount = sampleBuffer.withUnsafeSampleBuffer { samples in CMSampleBufferGetNumSamples(samples) }
        guard frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        let status = sampleBuffer.withUnsafeSampleBuffer { samples in
            CMSampleBufferCopyPCMDataIntoAudioBufferList(samples, at: 0, frameCount: Int32(frameCount), into: buffer.mutableAudioBufferList)
        }
        return status == noErr ? buffer : nil
    }

    /// Told once for each percent: a two-hour recording has some ten thousand buffers.
    private func report(_ seconds: Double) {
        guard durationSeconds > 0, seconds.isFinite else { return }
        let percent = min(99, Int(max(0, seconds) / durationSeconds * 100))
        guard percent > reportedPercent else { return }
        reportedPercent = percent
        reportProgress(Double(percent) / 100)
    }
}

/// Where the buffers of a recording's sound lie in its time, in seconds. The model counts on from one buffer to the next; a
/// buffer that does not follow the one before it, as where the sound starts after the picture or has a gap, says when it starts.
struct RecordedSoundTimeline {
    /// A shorter gap is the rounding of decoded times.
    private static let shortestGap = 0.05
    /// Where the sound read so far ends.
    private(set) var end = 0.0

    /// Takes in the next buffer.
    /// - Returns: Its time when it comes after a gap; nil when it follows the buffer before it.
    mutating func startAfterGap(ofBufferAt time: Double, lasting duration: Double) -> Double? {
        let isAfterGap = time.isFinite && time - end > Self.shortestGap
        end = (isAfterGap ? time : end) + duration
        return isAfterGap ? time : nil
    }
}
