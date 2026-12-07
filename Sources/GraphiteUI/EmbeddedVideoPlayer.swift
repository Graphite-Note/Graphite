/**
 * File: EmbeddedVideoPlayer.swift
 * -------------------------------
 * Layer: UI
 * Description: A video embed: its poster, name and length until played, then the system's player. Play, Download and
 *              Remove Download are apart, and a full-screen button opens the video full screen, before and while it plays.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 07/12/2026
 */

import AVFoundation
import SwiftUI
import GraphiteCore

/// An inline video: its poster, name, and length until played, then the system player. In an iCloud vault its bar offers
/// Download for a video only iCloud has, and its menu Remove Download for one on this device; Remove Download gives the
/// file's contents back to iCloud and never deletes the file.
struct EmbeddedMediaPlayer: View {
    let location: URL
    @Environment(\.readingMediaPlayers) private var mediaPlayers
    @Environment(\.videoDownloads) private var videoDownloads
    @State private var playback: EmbeddedMediaPlayback?
    /// The poster read for `loadedPosterLocation`.
    @State private var loadedPoster: EmbeddedVideoPoster?
    @State private var loadedPosterLocation: URL?
    /// What is happening to the file in iCloud, while something is.
    @State private var transfer: Transfer?
    /// The file is kept by iCloud, so it can be downloaded and given back.
    @State private var isInICloud = false
    /// iCloud refused the last Remove Download, as it does for a file it has not finished syncing; said in the bar.
    @State private var removalWasRefused = false

    enum Transfer: Equatable {
        /// Downloading, then playing: Play on a video only iCloud had.
        case downloadingToPlay
        /// Downloading, then showing the video full screen.
        case downloadingForFullScreen
        /// Downloading to keep it on this device, without playing.
        case downloading
        case removingDownload
    }

    /// The poster of this video: the one this view read, or until it has, the one read last for the file, so a view made
    /// again has its picture and size in its first frame.
    private var poster: EmbeddedVideoPoster? {
        loadedPosterLocation == location ? loadedPoster : EmbeddedVideoPosters.shared.lastPoster(for: location)
    }

    private var isOnlyInICloud: Bool { poster?.availability == .inICloud }
    private var name: String { location.lastPathComponent }

    var body: some View {
        Group {
            if poster?.availability != .unplayable {
                ZStack {
                    Color.black
                    if let playback, playback.location == location {
                        SystemVideoPlayer(player: playback.player)
                    } else {
                        posterView
                    }
                }
                .aspectRatio(poster?.aspectRatio ?? EmbeddedVideoPoster.defaultAspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.3)))
                .contextMenu { menuItems }
            } else {
                unplayableNotice
            }
        }
        .task(id: location) {
            if playback?.location != location { playback = mediaPlayers?.existingPlayback(for: location) }
            if loadedPosterLocation != location { transfer = nil; removalWasRefused = false }
            await readPoster()
        }
        .onDisappear {
            // Outside reading view nothing keeps the player, so the video stops out of view.
            guard let playback, mediaPlayers?.isKept(playback) != true else { return }
            playback.player.pause()
            self.playback = nil
        }
    }

    private func readPoster() async {
        let readLocation = location
        let readPoster = await EmbeddedVideoPosters.shared.poster(for: readLocation)
        let readIsInICloud = EmbeddedMediaDownload.isInICloud(readLocation)
        // A run replaced by a newer one (another video, or the row shown again) leaves the newer run's values alone.
        guard !Task.isCancelled, readLocation == location else { return }
        loadedPoster = readPoster
        loadedPosterLocation = readLocation
        isInICloud = readIsInICloud
    }

    // MARK: Poster

    private var posterView: some View {
        ZStack {
            Button {
                Task { await play() }
            } label: {
                ZStack {
                    if let image = poster?.image {
                        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    }
                    Group {
                        if transfer == .downloadingToPlay || transfer == .downloadingForFullScreen {
                            ProgressView().controlSize(.large).tint(.white)
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 64, height: 64).background(.black.opacity(0.55), in: Circle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(transfer != nil)
            .accessibilityLabel(isOnlyInICloud ? "Download and play \(name)" : "Play \(name)")
            VStack {
                Spacer()
                posterBar
            }
        }
    }

    /// The file's name, its length or where it is, and the video's buttons.
    private var posterBar: some View {
        HStack(spacing: 10) {
            Text(name).lineLimit(1)
            Spacer(minLength: 8)
            Group {
                switch transfer {
                case .downloadingToPlay, .downloadingForFullScreen, .downloading: Text("Downloading from iCloud…")
                case .removingDownload: Text("Removing download…")
                case nil:
                    if removalWasRefused {
                        Text("iCloud is still syncing it")
                    } else if isOnlyInICloud {
                        Text("In iCloud")
                    } else if let durationSeconds = poster?.durationSeconds {
                        Text(Duration.seconds(durationSeconds).formatted(.time(pattern: durationSeconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                            .monospacedDigit()
                    }
                }
            }
            .lineLimit(1)
            if transfer == .downloading {
                ProgressView().controlSize(.small).tint(.white)
            } else if isOnlyInICloud, transfer == nil {
                barButton("Download", systemImage: "icloud.and.arrow.down") { Task { await download() } }
            }
            barButton("Open in Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") { Task { await openFullScreen() } }
                .disabled(transfer != nil)
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More for \(name)")
        }
        .font(.caption.weight(.medium)).foregroundStyle(.white)
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 4)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
    }

    private func barButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel("\(title) \(name)")
    }

    /// The video's commands, in its bar's menu and its right-click or long-press menu.
    @ViewBuilder private var menuItems: some View {
        Button("Play", systemImage: "play") { Task { await play() } }.disabled(transfer != nil || playback?.location == location)
        Button("Open in Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") { Task { await openFullScreen() } }.disabled(transfer != nil)
        if isInICloud {
            Divider()
            if isOnlyInICloud {
                Button("Download", systemImage: "icloud.and.arrow.down") { Task { await download() } }.disabled(transfer != nil)
            } else {
                Button("Remove Download", systemImage: "icloud.slash") { Task { await removeDownload() } }.disabled(transfer != nil)
            }
        }
    }

    // MARK: Actions

    /// Plays the video, downloading it from iCloud first when only iCloud has it.
    private func play() async {
        guard let newPlayback = await preparedPlayback(downloading: .downloadingToPlay) else { return }
        newPlayback.play()
    }

    /// Shows the video full screen, playing, downloading it first when only iCloud has it.
    private func openFullScreen() async {
        guard let newPlayback = await preparedPlayback(downloading: .downloadingForFullScreen) else { return }
        VideoFullScreen.present(newPlayback)
    }

    /// The player of this video, made and shown in the embed, once its file is on this device; nil when the download left
    /// it in iCloud (no connection) or the row shows another video by now.
    private func preparedPlayback(downloading: Transfer) async -> EmbeddedMediaPlayback? {
        let playedLocation = location
        var downloadedToPlay = false
        if EmbeddedMediaDownload.isNotDownloaded(playedLocation) {
            transfer = downloading
            await EmbeddedMediaDownload.makeLocal(playedLocation)
            let readPoster = await EmbeddedVideoPosters.shared.poster(for: playedLocation)
            guard playedLocation == location else { return nil }
            transfer = nil
            loadedPoster = readPoster
            loadedPosterLocation = playedLocation
            guard readPoster.availability == .playable else { return nil }
            downloadedToPlay = true
        }
        let newPlayback: EmbeddedMediaPlayback
        if let playback, playback.location == playedLocation {
            newPlayback = playback
        } else {
            newPlayback = mediaPlayers?.playback(for: playedLocation) ?? EmbeddedMediaPlayback(location: playedLocation)
        }
        if downloadedToPlay, videoDownloads?.givesBackAfterPlaying(playedLocation) == true { newPlayback.givesDownloadBackWhenReleased = true }
        videoDownloads?.register(newPlayback)
        playback = newPlayback
        return newPlayback
    }

    /// Downloads the video without playing it, and keeps it on this device.
    private func download() async {
        let downloadedLocation = location
        transfer = .downloading
        if let videoDownloads { await videoDownloads.download(downloadedLocation) } else { await EmbeddedMediaDownload.makeLocal(downloadedLocation) }
        guard downloadedLocation == location else { return }
        transfer = nil
        await readPoster()
    }

    /// Gives the video's download back to iCloud, after letting go of its player. The file stays in the vault.
    private func removeDownload() async {
        let removedLocation = location
        transfer = .removingDownload
        removalWasRefused = false
        playback?.player.pause()
        playback?.givesDownloadBackWhenReleased = false
        playback = nil
        mediaPlayers?.release(removedLocation)
        var wasRefused = false
        do {
            if let videoDownloads {
                try await videoDownloads.removeDownload(removedLocation)
            } else {
                try await EmbeddedMediaDownload.giveBack(removedLocation)
            }
        } catch {
            // iCloud keeps a file it has not finished syncing ("cannot be evicted"): the video stays on this device, the bar says
            // why, and the menu offers Remove Download again.
            wasRefused = true
        }
        guard removedLocation == location else { return }
        transfer = nil
        removalWasRefused = wasRefused
        await readPoster()
    }

    /// Shown instead of a play button that could not play; the file can still be opened
    /// in another app.
    private var unplayableNotice: some View {
        HStack(spacing: 12) {
            Label("“\(name)” can't be played in Graphite.", systemImage: "film")
                .font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            ShareLink(item: location) { Label("Open In…", systemImage: "square.and.arrow.up") }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}
