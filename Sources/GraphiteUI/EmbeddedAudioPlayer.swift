/**
 * File: EmbeddedAudioPlayer.swift
 * -------------------------------
 * Layer: UI
 * Description: The player of an embedded recording, on a line of its own or inside a line of text. A recording
 *              only iCloud holds shows "In iCloud" and is downloaded when Play is pressed, then played; one
 *              that cannot be played says so, in the same space. The button follows the player through KVO,
 *              so it turns back to Play when the recording ends, and to Pause when another embed of the same
 *              recording starts it: a note's embeds of one recording share its player.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import SwiftUI
import AVFoundation

/// A compact player for audio embeds such as lecture recordings.
struct EmbeddedAudioPlayer: View {
    /// How the player is laid out: on a line of its own, or inside a line of text.
    enum Layout {
        /// The file's name over a slider and its times, as wide as the note.
        case block
        /// One row of fixed height, as Obsidian draws audio inside text and table cells:
        /// the button, the slider and the times; the name is the help and accessibility label.
        case inline
    }

    /// What the player opens: a recording, again after each download of it and once the note keeps a player for it.
    private struct OpenedRecording: Hashable {
        let location: URL
        let downloadsFinished: Int
        /// The player the note keeps for the recording. An embed opened before any was played has a player of its own,
        /// and takes up the note's when another embed starts one (HUNT-446).
        let playbackKeptByNote: ObjectIdentifier?
    }

    let location: URL
    let name: String
    var layout: Layout = .block
    @Environment(\.readingMediaPlayers) private var mediaPlayers
    @State private var playback: EmbeddedMediaPlayback?
    @State private var isPlaying = false
    private static let endToleranceSeconds = 0.25
    @State private var elapsedSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    /// The observer that moves the slider, kept with the player that has it.
    @State private var timeObservation = PlayerTimeObservation()
    /// Only iCloud holds the recording, so no player is opened until Play downloads it.
    @State private var isInICloud = false
    /// The recording being downloaded from iCloud, which may no longer be the one shown.
    @State private var downloadingLocation: URL?
    /// Counts the downloads that finished, so the player opens the recording again.
    @State private var downloadsFinished = 0
    /// The downloaded recording to play as soon as its player is open.
    @State private var playsWhenOpened: URL?
    /// AVFoundation cannot play the file, as one that is damaged or not audio.
    @State private var isUnplayable = false

    private var player: AVPlayer? { playback?.player }
    private var isDownloading: Bool { downloadingLocation == location }

    /// Said in place of the length while the recording is not ready to play.
    private var fileNotice: String? {
        if isDownloading { return "Downloading from iCloud…" }
        if isInICloud { return "In iCloud" }
        if isUnplayable { return "Can't be played in Graphite" }
        return nil
    }

    private var buttonTitle: String {
        if isInICloud { return "Download and Play" }
        if isUnplayable { return "Can't Be Played" }
        return isPlaying ? "Pause" : "Play"
    }

    private var buttonSymbol: String {
        if isInICloud { return "icloud.and.arrow.down" }
        if isUnplayable { return "exclamationmark.triangle" }
        return isPlaying ? "pause.fill" : "play.fill"
    }

    private var playButton: some View {
        ZStack {
            if isDownloading {
                ProgressView().controlSize(.small)
            } else {
                Button(buttonTitle, systemImage: buttonSymbol) { togglePlayback() }
                    .help(buttonTitle)
                    .labelStyle(.iconOnly)
                    .disabled(isUnplayable)
            }
        }
        .frame(minWidth: 28, minHeight: 28)
    }

    private var positionSlider: some View {
        Slider(value: Binding(get: { elapsedSeconds }, set: { newValue in
            elapsedSeconds = newValue
            player?.seek(to: CMTime(seconds: newValue, preferredTimescale: 600))
        }), in: 0...max(durationSeconds, 1))
        .disabled(player == nil || isUnplayable)
    }

    /// The inline row's position: a bar drawn by SwiftUI, dragged or clicked to seek.
    private var inlinePositionBar: some View {
        GeometryReader { geometry in
            let playedFraction = durationSeconds > 0 ? min(max(elapsedSeconds / durationSeconds, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.3))
                Capsule().fill(.tint).frame(width: geometry.size.width * playedFraction)
            }
            .frame(height: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                guard geometry.size.width > 0 else { return }
                seek(to: drag.location.x / geometry.size.width * durationSeconds)
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(Self.formatted(elapsedSeconds)) of \(Self.formatted(durationSeconds))")
        .accessibilityAdjustableAction { direction in
            let stepSeconds = direction == .increment ? 5.0 : -5.0
            seek(to: elapsedSeconds + stepSeconds)
        }
    }

    /// The inline row's button: a symbol SwiftUI draws, or a spinner while the recording downloads.
    private var inlineButton: some View {
        Button { togglePlayback() } label: {
            ZStack {
                if isDownloading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: buttonSymbol).font(.system(size: 15))
                }
            }
            .frame(width: 22).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDownloading || isUnplayable)
        .accessibilityLabel(isDownloading ? "Downloading" : buttonTitle)
    }

    private func seek(to seconds: Double) {
        guard durationSeconds > 0 else { return }
        elapsedSeconds = min(max(seconds, 0), durationSeconds)
        player?.seek(to: CMTime(seconds: elapsedSeconds, preferredTimescale: 600))
    }

    private static func formatted(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    @ViewBuilder private var controls: some View {
        switch layout {
        case .block:
            HStack(spacing: 12) {
                playButton.font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                    positionSlider
                    HStack {
                        Text(Self.formatted(elapsedSeconds))
                        Spacer()
                        Text(fileNotice ?? Self.formatted(durationSeconds))
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            .modifier(RecordingTranscriptMenuPlacement(recording: location))
        case .inline:
            // Fixed sizes, not the reader's text size: the text lays the row out at the
            // height `InlineAudioAttachment` gives it before the row is drawn. SwiftUI draws
            // both controls itself: on the Mac, a bordered button and a Slider are AppKit
            // views, which SwiftUI's hit test never reaches under the text's selection
            // overlay, even where that overlay leaves the player out.
            HStack(spacing: 8) {
                inlineButton
                inlinePositionBar
                Text(fileNotice ?? "\(Self.formatted(elapsedSeconds)) / \(Self.formatted(durationSeconds))")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.4), in: Capsule())
            .help(name)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name)
        }
    }

    var body: some View {
        controls
        .task(id: OpenedRecording(location: location, downloadsFinished: downloadsFinished,
                                  playbackKeptByNote: mediaPlayers?.existingPlayback(for: location).map(ObjectIdentifier.init))) { await open() }
        // Playback goes on out of view while the note keeps the player; one it does not keep,
        // such as in Live Preview, stops as the row goes.
        .onDisappear {
            timeObservation.stop()
            guard let playback, mediaPlayers?.isKept(playback) != true else { return }
            playback.player.pause()
            isPlaying = false
            self.playback = nil
        }
    }

    /// Opens the recording's player and follows it while the row is shown.
    private func open() async {
        // A row shown again, after it was scrolled out of view, finds its player where it was.
        // The note keeps a player once it plays, so rows never played hold none.
        let ownPlayback = playback?.location == location ? playback : nil
        // The row may now show another recording: the length and the file's state belong to the one before.
        if ownPlayback == nil { durationSeconds = 0; isInICloud = false; isUnplayable = false }
        // The note's player before the row's own: another embed of the recording may have started it.
        let keptPlayback = mediaPlayers?.existingPlayback(for: location) ?? ownPlayback
        // A recording only iCloud holds is downloaded when Play is pressed, not when its row is shown:
        // a note of lecture recordings would otherwise download every one of them as it scrolls by.
        if keptPlayback == nil, EmbeddedMediaDownload.isNotDownloaded(location) {
            isInICloud = true
            return
        }
        let currentPlayback = keptPlayback ?? EmbeddedMediaPlayback(location: location)
        playback = currentPlayback
        let audioPlayer = currentPlayback.player
        isPlaying = audioPlayer.rate != 0
        let currentSeconds = audioPlayer.currentTime().seconds
        elapsedSeconds = currentSeconds.isFinite ? currentSeconds : 0
        let loadedDuration = await Self.playableDuration(of: audioPlayer.currentItem?.asset)
        // The view may have gone while the duration loaded, or the row may show another recording by now:
        // a stale length would replace the new one, and an observer added now would never be removed.
        guard !Task.isCancelled else { return }
        guard let loadedDuration else {
            isUnplayable = true
            return
        }
        durationSeconds = loadedDuration
        timeObservation.start(on: audioPlayer, intervalSeconds: 0.5) { time in
            Task { @MainActor in elapsedSeconds = time.seconds }
        }
        if playsWhenOpened == location {
            playsWhenOpened = nil
            mediaPlayers?.keep(currentPlayback)
            currentPlayback.play()
            isPlaying = true
        }
        // The button follows the player, which stops by itself at the end of the recording or when a call or
        // another app interrupts it, and which another embed of the recording starts and pauses (HUNT-446).
        // The player is asked rather than the reported status, which may be older than a tap.
        for await _ in Self.playStatusChanges(of: audioPlayer) {
            let playsNow = audioPlayer.rate != 0
            if isPlaying != playsNow { isPlaying = playsNow }
        }
    }

    /// The player's `timeControlStatus`, the present one first and then each change, until the reading task ends.
    /// Observed by KVO itself, not through Combine's `publisher(for:).values`, which on macOS and iOS 27 hands over
    /// its first value only: the button never heard the player stop at the end of a recording and kept showing
    /// Pause (HUNT-439). Only the newest status is kept, as the reader asks the player for its rate anyway.
    static func playStatusChanges(of player: AVPlayer) -> AsyncStream<AVPlayer.TimeControlStatus> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { observedPlayer, _ in
                continuation.yield(observedPlayer.timeControlStatus)
            }
            continuation.onTermination = { _ in statusObservation.invalidate() }
        }
    }

    /// The recording's length in seconds, 0 when it is not known, or nil when AVFoundation cannot play the file:
    /// one that is damaged or not audio fails to load, and one it reads but cannot decode is not playable.
    static func playableDuration(of asset: AVAsset?) async -> Double? {
        guard let asset, case let (duration, isPlayable)? = try? await asset.load(.duration, .isPlayable), isPlayable else { return nil }
        return duration.seconds.isFinite ? duration.seconds : 0
    }

    private func togglePlayback() {
        if isInICloud { download(); return }
        guard let player, !isUnplayable else { return }
        if isPlaying {
            player.pause()
        } else {
            // Play after the end starts the recording again, as in other players.
            if durationSeconds > 0, player.currentTime().seconds >= durationSeconds - Self.endToleranceSeconds {
                player.seek(to: .zero); elapsedSeconds = 0
            }
            if let playback { mediaPlayers?.keep(playback); playback.play() }
        }
        isPlaying.toggle()
    }

    /// Downloads the recording from iCloud, then opens it and plays it. A download that leaves it in iCloud,
    /// as without a connection, leaves the row as it was, ready to try again.
    private func download() {
        let downloadedLocation = location
        guard downloadingLocation != downloadedLocation else { return }
        downloadingLocation = downloadedLocation
        Task {
            await EmbeddedMediaDownload.makeLocal(downloadedLocation)
            if downloadingLocation == downloadedLocation { downloadingLocation = nil }
            // The row may show another recording by now.
            guard downloadedLocation == location, !EmbeddedMediaDownload.isNotDownloaded(downloadedLocation) else { return }
            playsWhenOpened = downloadedLocation
            downloadsFinished += 1
        }
    }
}
