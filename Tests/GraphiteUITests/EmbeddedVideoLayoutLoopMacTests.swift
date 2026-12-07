/**
 * File: EmbeddedVideoLayoutLoopMacTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: A playing video embed on the Mac leaves the window's layout settled when the note changes around it
 *              (#359): with SwiftUI's VideoPlayer, AVKit's player view sat under SwiftUI's Auto Layout bridge, and in the
 *              app a callout unfolded beside a playing video made the window ask for constraint pass after pass until
 *              AppKit gave up ("more Update Constraints in Window passes than there are views in the window"): the
 *              spinning wait cursor, then the app quit. A test window does not loop with the old player either, so the
 *              test also pins what breaks the loop: AVKit's view sized by frame in a host of its own. It also checks that
 *              the inline player shows AVKit's full-screen button (#361).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// Whether the note's callout of parts is unfolded.
@Observable private final class FoldState {
    var isUnfolded = false
}

@MainActor
final class EmbeddedVideoLayoutLoopMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    /// The note of the report: a playing video, then a folded callout of 16 parts that is unfolded while it plays.
    private struct NoteWithVideos: View {
        let playing: URL
        let parts: URL
        @Bindable var fold: FoldState

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Video explainer").font(.headline)
                    EmbeddedMediaPlayer(location: playing)
                    Button("The same video in 16 short parts") { fold.isUnfolded.toggle() }
                    if fold.isUnfolded {
                        ForEach(0..<16, id: \.self) { partIndex in
                            Text("Part \(partIndex + 1)")
                            EmbeddedMediaPlayer(location: parts)
                        }
                    }
                    ForEach(0..<40, id: \.self) { paragraphIndex in
                        Text(String(repeating: "Cell voltage shifts with every program and erase cycle. ", count: 6) + "\(paragraphIndex)")
                    }
                }
                .padding(24)
                .frame(width: 700)
            }
        }
    }

    func testUnfoldingACalloutBesideAPlayingVideoLeavesTheWindowsLayoutSettled() async throws {
        let folder = try TemporaryVault.make(prefix: "VideoLayoutLoop", for: self).root
        let playing = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Full.mp4"), seconds: 4)
        let parts = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Part.mp4"), seconds: 1)
        let mediaPlayers = ReadingMediaPlayers()
        // Playing before the view is made, so the embed shows the system's player at once, as after Play.
        mediaPlayers.playback(for: playing).player.play()
        let fold = FoldState()

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 820), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NoteWithVideos(playing: playing, parts: parts, fold: fold)
            .environment(\.readingMediaPlayers, mediaPlayers))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the playing embed shows AVKit's player view") { Self.playerViewCount(in: window.contentView) == 1 }
        settle(window, seconds: 1)

        fold.isUnfolded = true
        let longestTurn = settle(window, seconds: 2)
        XCTAssertLessThan(longestTurn, 0.5, "Unfolding beside a playing video takes one layout, not a loop of constraint passes")
        fold.isUnfolded = false
        let longestTurnFolding = settle(window, seconds: 1)
        XCTAssertLessThan(longestTurnFolding, 0.5, "Folding again takes one layout too")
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
    }

    /// Lets the window lay out and draw for `seconds`, and returns the longest single turn of the main run loop.
    @discardableResult
    private func settle(_ window: NSWindow, seconds: TimeInterval) -> TimeInterval {
        let end = Date().addingTimeInterval(seconds)
        var longestTurn: TimeInterval = 0
        while Date() < end {
            let turnStart = Date()
            window.layoutIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            longestTurn = max(longestTurn, Date().timeIntervalSince(turnStart))
        }
        return longestTurn
    }

    private static func firstPlayerView(in view: NSView?) -> NSView? {
        guard let view, let playerViewClass = NSClassFromString("AVPlayerView") else { return nil }
        if view.isKind(of: playerViewClass) { return view }
        return view.subviews.lazy.compactMap { subview in firstPlayerView(in: subview) }.first
    }

    private static func playerViewCount(in view: NSView?) -> Int {
        guard let view, let playerViewClass = NSClassFromString("AVPlayerView") else { return 0 }
        return (view.isKind(of: playerViewClass) ? 1 : 0) + view.subviews.reduce(0) { count, subview in count + playerViewCount(in: subview) }
    }
}
#endif
