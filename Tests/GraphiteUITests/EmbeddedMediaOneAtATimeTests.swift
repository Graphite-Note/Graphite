/**
 * File: EmbeddedMediaOneAtATimeTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: One embedded video plays at a time: starting a second pauses the first, and the note's players, shared by
 *              Live Preview and the reading view, pause together for source mode.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 09/12/2026
 */

import AVFoundation
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Asked 2026-12-09: "playing a video then a nother does te first get paused?" It did not: both played.
@MainActor
final class EmbeddedMediaOneAtATimeTests: XCTestCase {
    func testStartingASecondVideoPausesTheFirstAndPausingLeavesTheOtherAlone() async throws {
        let folder = try TemporaryVault.make(prefix: "OneAtATime", for: self).root
        let firstClip = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("First.mp4"), seconds: 2)
        let secondClip = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Second.mp4"), seconds: 2)
        let first = EmbeddedMediaPlayback(location: firstClip)
        let second = EmbeddedMediaPlayback(location: secondClip)

        first.player.play()
        XCTAssertNotEqual(first.player.rate, 0)
        second.player.play()
        try await waitUntil("the first video pauses as the second starts", timeoutSeconds: 5) { first.player.rate == 0 }
        XCTAssertNotEqual(second.player.rate, 0, "The second plays")

        second.player.pause()
        XCTAssertEqual(first.player.rate, 0, "Pausing one starts no other")
    }

    func testTheNotesPlayersAreKeptAcrossViewsAndPausedForSourceMode() async throws {
        let folder = try TemporaryVault.make(prefix: "NotePlayers", for: self).root
        let clip = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Clip.mp4"), seconds: 2)
        let players = ReadingMediaPlayers()
        let playback = players.playback(for: clip)
        XCTAssertTrue(players.playback(for: clip) === playback, "Live Preview and the reading view find the same player")
        playback.player.play()
        players.pauseAll()
        XCTAssertEqual(playback.player.rate, 0)
        XCTAssertTrue(players.existingPlayback(for: clip) === playback, "Paused, the player is kept with its place")
    }

    /// Found on 2026-12-09: the picture viewer reached a video by its folder with links followed, the note's embed by the
    /// folder as opened, so the viewer made a second player and the video started over. The Mac's temporary folder, like a
    /// device's vault, is reached both as `/var/…` and as `/private/var/…`.
    func testThePlayerOfAFileIsFoundByEveryFormOfItsURL() async throws {
        let folder = try TemporaryVault.make(prefix: "PlayerForms", for: self).root
        let clip = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Clip.mp4"), seconds: 1)
        let followedLinks = clip.resolvingSymlinksInPath()
        let privatePath = clip.path.hasPrefix("/private/") ? clip.path : "/private" + clip.path
        let otherForms = [URL(fileURLWithPath: privatePath), URL(fileURLWithPath: String(privatePath.dropFirst("/private".count))), followedLinks,
                          URL(fileURLWithPath: clip.deletingLastPathComponent().path + "/./" + clip.lastPathComponent),
                          URL(fileURLWithPath: clip.lastPathComponent, relativeTo: clip.deletingLastPathComponent())]
        let players = ReadingMediaPlayers()
        let playback = players.playback(for: clip)
        for form in otherForms {
            XCTAssertTrue(players.existingPlayback(for: form) === playback, "Found by \(form)")
            XCTAssertTrue(playback.plays(form), "Plays \(form)")
        }
        XCTAssertFalse(playback.plays(folder.appendingPathComponent("Other.mp4")))
        players.keepPlaybacks(for: [otherForms[0]])
        XCTAssertTrue(players.isKept(playback), "Kept for its embed under another form of its URL")
    }

    /// Found on 2026-12-09: closed on a video only the viewer had played, the note's embed kept its poster while the video
    /// played on unseen. The embed watches the note's players for its file's.
    func testAnEmbedIsToldWhenThePictureViewerMakesItsVideosPlayerAndNotWhenNothingChanges() async throws {
        let folder = try TemporaryVault.make(prefix: "PlayerMade", for: self).root
        let clip = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Clip.mp4"), seconds: 1)
        let players = ReadingMediaPlayers()
        let told = TellingCount()
        withObservationTracking { _ = players.existingPlayback(for: clip) } onChange: { told.count += 1 }
        let playback = players.playback(for: clip.resolvingSymlinksInPath())
        XCTAssertEqual(told.count, 1, "The embed hears of the player the viewer made")
        XCTAssertTrue(players.existingPlayback(for: clip) === playback)

        told.count = 0
        withObservationTracking { _ = players.existingPlayback(for: clip) } onChange: { told.count += 1 }
        players.keepPlaybacks(for: [clip])
        XCTAssertEqual(told.count, 0, "A rebuild of the note that keeps every player tells no embed")
    }
}

/// How often an observer was told of a change; observation calls it on the thread that changed the players, here the test's.
private final class TellingCount: @unchecked Sendable {
    var count = 0
}
