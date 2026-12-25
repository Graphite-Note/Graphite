/**
 * File: WorkspaceRecordingTimeLinks.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Links to a time in a recording or a video: they play it from there, in the note that embeds it or in its own tab.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AVFoundation
import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Follows a link such as `[[Lecture.m4a#t=83|1:23]]`. A note that shows the recording plays it there, so the text stays in
    /// view; from anywhere else the recording opens in a tab.
    func followTimeLink(to recording: VaultPath, at time: MediaTimeFragment, from source: VaultPath, placement: TabPlacement) async {
        let playback: EmbeddedMediaPlayback?
        if placement == .currentTab, let players = await playersShowing(recording, in: source) {
            playback = await seek(recording, to: time, in: players) { [self] in isInFront(source) && openMarkdownSession(at: source)?.viewMode != .source }
        } else {
            playback = await openRecording(recording, at: time, placement: placement, takesFocus: placement != .currentTab).playback
        }
        playback?.play()
    }

    /// Opens the recording in a tab with its player at `time`, without playing it.
    func openRecording(_ recording: VaultPath, at time: MediaTimeFragment, placement: TabPlacement, takesFocus: Bool) async
        -> (tabID: UUID?, playback: EmbeddedMediaPlayback?) {
        guard let tabID = await open(recording, placement: placement, takesFocus: takesFocus) else { return (nil, nil) }
        return (tabID, await seek(recording, to: time, in: document(for: tabID).recordingPlayers) { [self] in isInFront(recording) })
    }

    /// Whether a side of the window shows the file.
    private func isInFront(_ path: VaultPath) -> Bool {
        layout.groups.contains { group in group.activeTab.path == path }
    }

    /// The players of the note at `source` when it is open, embeds the recording and shows its embeds; nil otherwise.
    func playersShowing(_ recording: VaultPath, in source: VaultPath) async -> ReadingMediaPlayers? {
        guard let session = openMarkdownSession(at: source), session.viewMode != .source else { return nil }
        for embed in LivePreviewText.embeds(in: session.text) {
            // Only the names that can be the recording's are looked up in the index.
            let writtenPath = WikiLinkResolver.pathPart(embed.target)
            let name = (embed.isWiki ? writtenPath : writtenPath.removingPercentEncoding ?? writtenPath).split(separator: "/").last
            // By the common capitals: in Turkish `interview.m4a` is not `Interview.m4a`, which the link still finds.
            guard let name, name.caseInsensitiveCompare(recording.name) == .orderedSame else { continue }
            if await resolveLink(embed.target, from: source, isWiki: embed.isWiki) == recording { return session.mediaPlayers }
        }
        return nil
    }

    /// Moves the recording's player to `time`, once a recording only iCloud has is on this device.
    /// - Parameter isShown: Asked after the download, which can take minutes: whether what the player is in is still there to
    ///   be seen. A recording the person has left is not played.
    /// - Returns: Nil without the recording's file, and when it is no longer shown.
    func seek(_ recording: VaultPath, to time: MediaTimeFragment, in players: ReadingMediaPlayers,
              isShown: () -> Bool = { true }) async -> EmbeddedMediaPlayback? {
        guard let root = folderAccess?.root, let location = try? recording.url(in: root) else { return nil } // Outside the vault: nothing to play.
        await EmbeddedMediaDownload.makeLocal(location)
        guard !EmbeddedMediaDownload.isNotDownloaded(location), isShown() else { return nil }
        let playback = players.playback(for: location)
        move(playback.player, to: time)
        return playback
    }

    /// Not awaited: AVFoundation refuses a completion handler, which waiting needs, for a player whose file is not read yet.
    private func move(_ player: AVPlayer, to time: MediaTimeFragment) {
        player.seek(to: CMTime(value: CMTimeValue(time.seconds), timescale: 1), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
