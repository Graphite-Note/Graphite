/**
 * File: EmbeddedVideoLayoutLoopMacTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: A video embed played on the Mac leaves the window's layout settled (#359): with SwiftUI's VideoPlayer,
 *              AVKit's player view sat under SwiftUI's Auto Layout bridge, and Play in a row of a lazy stack, as the
 *              reading view lays a note out, made the window ask for constraint pass after pass until AppKit gave up
 *              ("more Update Constraints in Window passes than there are views in the window"): the spinning wait
 *              cursor, then the app quit. The test plays the video, unfolds and folds a callout of parts beside it, and
 *              counts the window's update-constraints passes, which ran away with the old player put back. It also pins
 *              what breaks the loop (AVKit's view sized by frame in a host of its own) and checks that the inline player
 *              shows AVKit's full-screen button (#361).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
 */

#if os(macOS)
import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// Whether the note's callout of parts is unfolded.
@Observable private final class FoldState {
    var isUnfolded = false
}

/// A window that counts its update-constraints passes. AppKit runs one pass for each call of `updateConstraintsIfNeeded`,
/// a few for each change of the window, and calls it again for as long as a view asks for another pass; past as many
/// passes as the window has views it throws, which ends the test process. Past `runawayPassesPerTurn` passes between two
/// of the test's turns the window stops handing them to AppKit until the test's next turn, so the test reports the loop
/// instead of being ended by it.
private final class UpdateConstraintsPassCountingWindow: NSWindow {
    /// Far above the few passes a change of the note takes, and far below the window's number of views. With the old
    /// player Play ran past it in one turn; with the fixed one no turn runs more than a few.
    static let runawayPassesPerTurn = 40
    private var passesThisTurn = 0
    /// The most passes between two of the test's turns since `startCounting`.
    private(set) var mostPassesInOneTurn = 0
    private(set) var hadRunawayPasses = false

    override func updateConstraintsIfNeeded() {
        passesThisTurn += 1
        mostPassesInOneTurn = max(mostPassesInOneTurn, passesThisTurn)
        guard passesThisTurn <= Self.runawayPassesPerTurn else {
            hadRunawayPasses = true
            return
        }
        super.updateConstraintsIfNeeded()
    }

    /// Called at each of the test's turns: the passes since were one turn's.
    func endTurn() {
        passesThisTurn = 0
    }

    func startCounting() {
        passesThisTurn = 0
        mostPassesInOneTurn = 0
        hadRunawayPasses = false
    }
}

@MainActor
final class EmbeddedVideoLayoutLoopMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    /// The note of the report as the reading view lays it out, one row of a lazy stack per block: a video, a folded
    /// callout of the video's 16 parts, then a long text. In a plain stack, or with the video already playing when its
    /// row is made, the old player does not loop: the loop came when Play put the player in place of the poster.
    private struct NoteWithVideos: View {
        let playing: URL
        let parts: URL
        @Bindable var fold: FoldState

        var body: some View {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text("Video explainer").font(.headline)
                    EmbeddedMediaPlayer(location: playing)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("The same video in 16 short parts")
                        if fold.isUnfolded {
                            ForEach(0..<16, id: \.self) { partIndex in
                                Text("Part \(partIndex + 1)")
                                EmbeddedMediaPlayer(location: parts)
                            }
                        }
                    }
                    ForEach(0..<60, id: \.self) { paragraphIndex in
                        Text(String(repeating: "Cell voltage shifts with every program and erase cycle. ", count: 6) + "\(paragraphIndex)")
                    }
                }
                .padding(24)
                .frame(width: 700)
            }
        }
    }

    func testPlayingAVideoAndUnfoldingACalloutBesideItLeavesTheWindowsLayoutSettled() async throws {
        let folder = try TemporaryVault.make(prefix: "VideoLayoutLoop", for: self).root
        // Generated clips have a picture track only: nothing can be heard.
        let playing = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Full.mp4"), seconds: 8)
        let parts = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Part.mp4"), seconds: 1)
        let mediaPlayers = ReadingMediaPlayers()
        let fold = FoldState()
        let window = UpdateConstraintsPassCountingWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 820), styleMask: [.titled, .resizable],
                                                         backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NoteWithVideos(playing: playing, parts: parts, fold: fold)
            .environment(\.readingMediaPlayers, mediaPlayers))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the embed shows its poster") { EmbeddedVideoPosters.shared.lastPoster(for: playing) != nil }

        // Play, as the embed's Play does: the embed shows the note's player of the video in place of its poster.
        let playback = mediaPlayers.playback(for: playing)
        playback.player.isMuted = true
        window.startCounting()
        playback.play()
        try await waitUntil("the playing embed shows AVKit's player view") {
            window.endTurn()
            return Self.playerViewCount(in: window.contentView) == 1
        }
        try await waitUntilTheVideoPlays(playback.player, onFor: 1.5, in: window)
        fold.isUnfolded = true
        try await waitUntilTheVideoPlays(playback.player, onFor: 1, in: window)
        fold.isUnfolded = false
        try await waitUntilTheVideoPlays(playback.player, onFor: 0.5, in: window)
        XCTAssertFalse(window.hadRunawayPasses, "Play, unfolding and folding take a few constraint passes each, not pass after pass")
        XCTAssertLessThan(window.mostPassesInOneTurn, 20, "No turn of the main thread runs more than a few update-constraints passes")
        XCTAssertEqual(Self.playerViewCount(in: window.contentView), 1, "The video plays on through both")

        // What breaks the loop: AVKit's view is sized by its frame inside a host with no constraints of its own, never by
        // SwiftUI's Auto Layout bridge, where it was with SwiftUI's VideoPlayer.
        let playerView = try XCTUnwrap(Self.firstPlayerView(in: window.contentView))
        XCTAssertTrue(playerView.superview is SystemVideoPlayerHostView, "AVKit's view sits in the frame-sized host")
        XCTAssertTrue(playerView.translatesAutoresizingMaskIntoConstraints, "AVKit's view is sized by its frame")
        XCTAssertEqual(playerView.superview?.bounds.size, playerView.frame.size, "It fills its host")
        let hostConstraints = playerView.superview?.constraints ?? []
        XCTAssertTrue(hostConstraints.allSatisfy { constraint in String(describing: type(of: constraint)) == "NSAutoresizingMaskLayoutConstraint" },
                      "The host ties AVKit's view by none but the constraints AppKit makes from its frame")
        // Read by name, so the test names nothing of AVKit, as EmbeddedVideoPlayerMacTests does not.
        XCTAssertEqual(playerView.value(forKey: "showsFullScreenToggleButton") as? Bool, true,
                       "The inline player shows AVKit's full-screen button (#361), off by default in an AVPlayerView")
        playback.player.pause()
    }

    /// Waits until the video's own clock has moved on by `seconds`, ending one of the window's turns at each look. It
    /// waits by suspending, never by running the run loop from the test: the test runs as one job of the main queue, so
    /// a run loop run inside it never runs the main queue's other jobs, and AVPlayer, which reports there that its item
    /// is ready, never starts. The first version of this test waited that way, its video never played, and the old
    /// player did not loop in it.
    private func waitUntilTheVideoPlays(_ player: AVPlayer, onFor seconds: Double, in window: UpdateConstraintsPassCountingWindow) async throws {
        let startSeconds = player.currentTime().seconds
        try await waitUntil("the video plays on for \(seconds) s", pollingIntervalSeconds: 0.01) {
            window.endTurn()
            return player.currentTime().seconds >= startSeconds + seconds
        }
    }

    private static func firstPlayerView(in view: NSView?) -> NSView? {
        guard let view, let playerViewClass = NSClassFromString("AVPlayerView") else { return nil }
        if view.isKind(of: playerViewClass) { return view }
        return view.subviews.lazy.map { subview in firstPlayerView(in: subview) }.first { found in found != nil } ?? nil
    }

    private static func playerViewCount(in view: NSView?) -> Int {
        guard let view, let playerViewClass = NSClassFromString("AVPlayerView") else { return 0 }
        return (view.isKind(of: playerViewClass) ? 1 : 0) + view.subviews.reduce(0) { count, subview in count + playerViewCount(in: subview) }
    }
}
#endif
