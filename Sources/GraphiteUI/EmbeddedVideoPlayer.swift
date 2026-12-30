/**
 * File: EmbeddedVideoPlayer.swift
 * -------------------------------
 * Layer: UI
 * Description: A video embed: its poster, name and length until played, then the system's player. Play, Download,
 *              Offload and Keep Downloaded are apart, and a full-screen button opens the video full screen, before and
 *              while it plays.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 30/12/2026
 */

import AVFoundation
import SwiftUI
import GraphiteCore

/// An inline video: its poster, name, and length until played, then the system player. In a vault kept in iCloud or
/// another cloud its bar offers Download for a video only the cloud has, and its menu Offload for one on this device and
/// Keep Downloaded; Offload leaves the file's contents to the cloud and never deletes the file. A vault kept only on this
/// device shows none of them.
struct EmbeddedMediaPlayer: View {
    let location: URL
    @Environment(\.readingMediaPlayers) private var mediaPlayers
    @Environment(\.videoDownloads) private var videoDownloads
    @Environment(\.readingImageActions) private var imageActions
    @State private var playback: EmbeddedMediaPlayback?
    /// The poster read for `loadedPosterLocation`.
    @State private var loadedPoster: EmbeddedVideoPoster?
    @State private var loadedPosterLocation: URL?
    /// What is happening to the file in the cloud, while something is.
    @State private var transfer: Transfer?
    /// The file is kept by iCloud or another cloud, so it can be downloaded and offloaded.
    @State private var isInCloud = false
    /// The cloud refused the last Offload, as it does for a file it has not finished syncing; said in the bar.
    @State private var offloadWasRefused = false
    /// The last download left the video in the cloud, as without a connection; said in the bar until it is tried again.
    @State private var downloadFailed = false

    enum Transfer: Equatable {
        /// Downloading, then playing: Play on a video only the cloud had.
        case downloadingToPlay
        /// Downloading, then showing the video full screen.
        case downloadingForFullScreen
        /// Downloading to keep it on this device, without playing.
        case downloading
        case offloading
    }

    /// The poster of this video: the one this view read, or until it has, the one read last for the file, so a view made
    /// again has its picture and size in its first frame.
    private var poster: EmbeddedVideoPoster? {
        loadedPosterLocation == location ? loadedPoster : EmbeddedVideoPosters.shared.lastPoster(for: location)
    }

    /// Only the cloud has the video's contents, or those here could not be read: Play and Download download it first.
    private var needsDownload: Bool { poster?.availability == .inCloud }
    private var name: String { location.lastPathComponent }
    private var cloudName: String { EmbeddedMediaDownload.cloudName(of: location) }
    private var isKeptDownloaded: Bool { videoDownloads?.isKeptDownloaded(location) ?? false }

    var body: some View {
        Group {
            if poster?.availability != .unplayable {
                ZStack {
                    Color.black
                    if let playback, playback.plays(location) {
                        SystemVideoPlayer(player: playback.player)
                        #if canImport(UIKit)
                            // The system's inline controls have no full-screen button on the iPad and the phone.
                            .overlay(alignment: .topTrailing) { playingFullScreenButton }
                        #endif
                    } else {
                        posterView
                    }
                }
                .aspectRatio(poster?.aspectRatio ?? EmbeddedVideoPoster.defaultAspectRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius))
                // The phone's and the iPad's viewer opens from the video's place and closes back into it.
                .pictureAnchor(path: vaultPath(of: location), shownImage: poster?.image)
                .overlay(RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius).strokeBorder(.secondary.opacity(0.3)))
                .modifier(EmbeddedVideoMenuPlacement(video: location, player: shownPlayer, state: { menuState }, perform: perform))
            } else {
                UnplayableVideoNotice(location: location)
            }
        }
        // A player the picture viewer made for this video, which plays on in the note once the viewer closes on it.
        .onChange(of: keptPlaybackIdentity) {
            if let kept = mediaPlayers?.existingPlayback(for: location), kept !== playback { playback = kept }
        }
        .task(id: location) {
            if playback?.plays(location) != true { playback = mediaPlayers?.existingPlayback(for: location) }
            if loadedPosterLocation != location { transfer = nil; offloadWasRefused = false; downloadFailed = false }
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
        let readIsInCloud = EmbeddedMediaDownload.isInCloud(readLocation)
        // A run replaced by a newer one (another video, or the row shown again) leaves the newer run's values alone.
        guard !Task.isCancelled, readLocation == location else { return }
        loadedPoster = readPoster
        loadedPosterLocation = readLocation
        isInCloud = readIsInCloud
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
            .accessibilityLabel(needsDownload ? "Download and play \(name)" : "Play \(name)")
            VStack {
                Spacer()
                posterBar
            }
        }
    }

    #if canImport(UIKit)
    /// Open in Full Screen over a playing video, across from the system's AirPlay button: the video goes on playing in the
    /// picture viewer, which swipes on to the note's other pictures and videos.
    private var playingFullScreenButton: some View {
        Button { Task { await openFullScreen() } } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.45), in: Circle())
                .frame(width: 44, height: 44) // A fingertip's target around the smaller circle.
                .contentShape(Rectangle())
                .padding(4)
        }
        .buttonStyle(.pressedFeedback)
        .accessibilityLabel("Open \(name) in Full Screen")
    }
    #endif

    /// The file's name, its length or where it is, and the video's buttons.
    private var posterBar: some View {
        HStack(spacing: 10) {
            Text(name).lineLimit(1)
            Spacer(minLength: 8)
            barStatus.lineLimit(1)
            if isKeptDownloaded {
                Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold))
                    .help("Kept Downloaded").accessibilityLabel("Kept downloaded")
            }
            if transfer == .downloading {
                ProgressView().controlSize(.small).tint(.white)
            } else if needsDownload, transfer == nil {
                barButton("Download", systemImage: "icloud.and.arrow.down") { Task { await download() } }
            }
            barButton("Open in Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") { Task { await openFullScreen() } }
                .disabled(transfer != nil)
            Menu {
                EmbeddedVideoMenuItems(state: menuState, perform: perform)
            } label: {
                Image(systemName: "ellipsis").frame(width: Self.barButtonSide, height: Self.barButtonSide).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .pointerHoverHighlight()
            .accessibilityLabel("More for \(name)")
        }
        .font(.caption.weight(.medium)).foregroundStyle(.white)
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, Self.barVerticalPadding)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
    }

    /// What the bar says of the video: what happens to it in the cloud, where it is, or its length.
    @ViewBuilder private var barStatus: some View {
        switch transfer {
        case .downloadingToPlay, .downloadingForFullScreen, .downloading: Text("Downloading from \(cloudName)…")
        case .offloading: Text("Offloading…")
        case nil:
            if offloadWasRefused {
                Text("\(cloudName == "iCloud" ? "iCloud" : "The cloud") is still syncing it")
            } else if needsDownload {
                Text(Self.cloudOnlyWords(cloudName: cloudName, downloadFailed: downloadFailed))
            } else if let durationSeconds = poster?.durationSeconds {
                Text(Duration.seconds(durationSeconds).formatted(.time(pattern: durationSeconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                    .monospacedDigit()
            }
        }
    }

    /// What the bar says of a video only the cloud has: where it is, or that it could not be downloaded, without which a
    /// failed download looked as if the click had not been heard.
    static func cloudOnlyWords(cloudName: String, downloadFailed: Bool) -> String {
        downloadFailed ? "Couldn't download it from \(cloudName)" : "In \(cloudName)"
    }

    /// A fingertip's target on the iPhone and the iPad; the pointer's on the Mac.
    #if os(macOS)
    static let barButtonSide: CGFloat = 28
    private static let barVerticalPadding: CGFloat = 4
    #else
    static let barButtonSide: CGFloat = 44
    private static let barVerticalPadding: CGFloat = 0
    #endif

    private func barButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 13, weight: .semibold))
                .frame(width: Self.barButtonSide, height: Self.barButtonSide).contentShape(Rectangle())
        }
        .buttonStyle(.pressedFeedback)
        .pointerHoverHighlight()
        .help(title)
        .accessibilityLabel("\(title) \(name)")
    }

    /// What the video's menus offer now.
    private var menuState: EmbeddedVideoMenuState {
        EmbeddedVideoMenuState(isInCloud: isInCloud, needsDownload: needsDownload, keepsDownloads: videoDownloads != nil,
                               isKeptDownloaded: isKeptDownloaded, transfer: transfer, isPlaying: (shownPlayer?.rate ?? 0) != 0)
    }

    /// The system player shown in place of the poster, whose running or pausing the menus follow.
    private var shownPlayer: AVPlayer? {
        playback.flatMap { playback in playback.plays(location) ? playback.player : nil }
    }

    // MARK: Actions

    private func perform(_ command: EmbeddedVideoCommand) {
        Task {
            switch command {
            case .play: await play()
            case .openInFullScreen: await openFullScreen()
            case .download: await download()
            case .offload: await offload()
            case .keepDownloaded:
                if let videoDownloads { await keepDownloaded(!isKeptDownloaded, videoDownloads: videoDownloads) }
            }
        }
    }

    /// Plays the video, downloading it first when only the cloud has it.
    private func play() async {
        guard let newPlayback = await preparedPlayback(downloading: .downloadingToPlay) else { return }
        newPlayback.startOverIfFinished()
        newPlayback.play()
    }

    /// Shows the video full screen, playing, downloading it first when only the cloud has it. On the phone and the iPad it
    /// shows in the picture viewer, among the note's pictures and videos, which a swipe turns through (asked 2026-12-09);
    /// elsewhere, and outside a note, alone.
    private func openFullScreen() async {
        guard let newPlayback = await preparedPlayback(downloading: .downloadingForFullScreen) else { return }
        if let viewVideo = imageActions?.viewVideo, let path = vaultPath(of: newPlayback.location) {
            viewVideo(path, newPlayback)
            return
        }
        VideoFullScreen.present(newPlayback)
    }

    /// The note's player of this video, which the picture viewer may have made.
    private var keptPlaybackIdentity: ObjectIdentifier? {
        mediaPlayers?.existingPlayback(for: location).map(ObjectIdentifier.init)
    }

    /// The video's path in the open vault; nil for a file outside it.
    private func vaultPath(of fileLocation: URL) -> VaultPath? {
        guard let root = videoDownloads?.vaultRoot else { return nil }
        let rootPath = root.standardizedFileURL.path
        let filePath = fileLocation.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath + "/") else { return nil }
        return try? VaultPath(String(filePath.dropFirst(rootPath.count + 1))) // Not a vault path: the video shows alone.
    }

    /// The player of this video, made and shown in the embed, once its file is on this device; nil when the download left
    /// it in the cloud (no connection), the file still cannot be read, or the row shows another video by now.
    private func preparedPlayback(downloading: Transfer) async -> EmbeddedMediaPlayback? {
        let playedLocation = location
        var downloadedToPlay = false
        if needsDownload || EmbeddedMediaDownload.isNotDownloaded(playedLocation) {
            transfer = downloading
            downloadFailed = false
            await EmbeddedMediaDownload.makeLocal(playedLocation, evenWhenDownloaded: true)
            let readPoster = await EmbeddedVideoPosters.shared.poster(for: playedLocation, wasJustDownloaded: true)
            guard playedLocation == location else { return nil }
            transfer = nil
            loadedPoster = readPoster
            loadedPosterLocation = playedLocation
            guard readPoster.availability == .playable else {
                downloadFailed = readPoster.availability == .inCloud
                return nil
            }
            downloadedToPlay = true
        }
        let newPlayback: EmbeddedMediaPlayback
        if let playback, playback.plays(playedLocation) {
            newPlayback = playback
        } else {
            newPlayback = mediaPlayers?.playback(for: playedLocation) ?? EmbeddedMediaPlayback(location: playedLocation)
        }
        if downloadedToPlay, videoDownloads?.offloadsWhenReleased(playedLocation) == true { newPlayback.offloadsWhenReleased = true }
        videoDownloads?.register(newPlayback)
        playback = newPlayback
        return newPlayback
    }

    /// Downloads the video without playing it. The device's offload delay counts from now, unless it is kept downloaded.
    private func download() async {
        let downloadedLocation = location
        transfer = .downloading
        downloadFailed = false
        if let videoDownloads { await videoDownloads.download(downloadedLocation) } else { await EmbeddedMediaDownload.makeLocal(downloadedLocation) }
        guard downloadedLocation == location else { return }
        transfer = nil
        downloadFailed = EmbeddedMediaDownload.isNotDownloaded(downloadedLocation)
        await readPoster()
    }

    /// Keep Downloaded: on, the video is downloaded if it is not and stays until offloaded by hand or by the red Offload
    /// All, Including Kept; off, the device's delay offloads it again.
    private func keepDownloaded(_ isKept: Bool, videoDownloads: VideoDownloads) async {
        let keptLocation = location
        let downloadsNow = isKept && needsDownload
        if downloadsNow { transfer = .downloading; downloadFailed = false }
        await videoDownloads.setKeptDownloaded(isKept, keptLocation)
        playback?.offloadsWhenReleased = playback.map { playback in videoDownloads.offloadsWhenReleased(playback.location) } ?? false
        guard keptLocation == location, downloadsNow else { return }
        transfer = nil
        downloadFailed = EmbeddedMediaDownload.isNotDownloaded(keptLocation)
        await readPoster()
    }

    /// Offloads the video, after letting go of its player: its contents leave this device, the file stays in the vault and
    /// in the cloud. Asked again while the cloud answers, it asks the cloud again.
    private func offload() async {
        let offloadedLocation = location
        transfer = .offloading
        offloadWasRefused = false
        downloadFailed = false
        playback?.player.pause()
        playback?.offloadsWhenReleased = false
        playback = nil
        mediaPlayers?.release(offloadedLocation)
        var wasRefused = false
        do {
            if let videoDownloads {
                try await videoDownloads.offload(offloadedLocation)
            } else {
                try await EmbeddedMediaDownload.offload(offloadedLocation)
            }
        } catch {
            // The cloud keeps a file it has not finished syncing ("cannot be evicted"): the video stays on this device, the bar
            // says why, and the menu offers Offload again.
            wasRefused = true
        }
        guard offloadedLocation == location else { return }
        transfer = nil
        offloadWasRefused = wasRefused
        await readPoster()
    }
}

/// Shown instead of a play button that could not play; the file can still be opened in another app. On the Mac a share link
/// opens no app: its menu only sends the file (Mail, AirDrop), so the app the Mac opens such files with is opened.
private struct UnplayableVideoNotice: View {
    let location: URL

    var body: some View {
        HStack(spacing: 12) {
            Label("“\(location.lastPathComponent)” can't be played in Graphite.", systemImage: "film")
                .font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            #if os(macOS)
                Button("Open in Default App", systemImage: "arrow.up.forward.app") { NSWorkspace.shared.open(location) }
            #else
                ShareLink(item: location) { Label("Open In…", systemImage: "square.and.arrow.up") }
            #endif
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius))
    }
}
