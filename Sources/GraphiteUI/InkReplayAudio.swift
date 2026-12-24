/**
 * File: InkReplayAudio.swift
 * --------------------------
 * Layer: UI
 * Description: The sound of a replayed recording: what a replay needs of a player, and the player of an audio file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import AVFoundation

/// What a replay needs of the recording it follows. The file's player conforms to it; tests use one without sound, whose
/// time they move by hand.
@MainActor
protocol InkReplayAudio: AnyObject {
    /// Where the recording is, or is on its way to after a seek.
    var currentSeconds: Double { get }
    /// False once the recording ended, or another player or a call stopped it.
    var isPlaying: Bool { get }
    func play(atSpeed speed: Double)
    func pause()
    func seek(to seconds: Double)
    /// The recording's length; nil when the file cannot be played.
    func loadLength() async -> Double?
}

/// Plays a recording's file with the player of the recordings embedded in notes: starting one pauses the others, and a
/// process that hosts tests is silent (`EmbeddedMediaPlayback`).
@MainActor
final class RecordingFileReplayAudio: InkReplayAudio {
    private let playback: EmbeddedMediaPlayback
    /// The place the last seek asked for, while the player is still on its way there.
    private var pendingSeekSeconds: Double?
    private var seekCount = 0

    init(location: URL) {
        playback = EmbeddedMediaPlayback(location: location)
        // Speech at another speed keeps its pitch.
        playback.player.currentItem?.audioTimePitchAlgorithm = .timeDomain
    }

    var currentSeconds: Double {
        if let pendingSeekSeconds { return pendingSeekSeconds }
        let seconds = playback.player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    var isPlaying: Bool { playback.player.rate != 0 }

    func play(atSpeed speed: Double) {
        playback.player.defaultRate = Float(speed)
        playback.play()
    }

    func pause() { playback.player.pause() }

    func seek(to seconds: Double) {
        pendingSeekSeconds = seconds
        seekCount += 1
        let seek = seekCount
        playback.player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekCount == seek else { return }
                self.pendingSeekSeconds = nil
            }
        }
    }

    func loadLength() async -> Double? {
        await EmbeddedAudioPlayer.playableDuration(of: playback.player.currentItem?.asset)
    }
}
