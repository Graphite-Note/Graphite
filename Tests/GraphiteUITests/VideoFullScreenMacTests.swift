/**
 * File: VideoFullScreenMacTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A video embed's Open in Full Screen on the Mac (Docs/Video-embeds-todo.md section 3): the window of its own
 *              shows the embed's player, enters and leaves full screen as a window of its own, and closing it lets the
 *              player go back to the note, which keeps playing it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if os(macOS)
import AppKit
import AVKit
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VideoFullScreenMacTests: XCTestCase {
    private func makePlayback() throws -> EmbeddedMediaPlayback {
        // No file is there: the window is built whether the file plays or not, and nothing can be heard.
        EmbeddedMediaPlayback(location: try TemporaryVault.make(prefix: "VideoFullScreen", for: self).root.appendingPathComponent("Clip.mp4"))
    }

    func testTheWindowShowsTheEmbedsOwnPlayerWithControlsAndCanEnterFullScreen() throws {
        let playback = try makePlayback()
        let window = VideoFullScreenWindow(playback: playback)
        defer { window.close() }
        let playerView = try XCTUnwrap(window.contentView as? AVPlayerView, "AVKit's player fills the window")
        XCTAssertTrue(playerView.player === playback.player, "It plays the embed's own player, so the video plays on from where it was")
        XCTAssertEqual(playerView.controlsStyle, .floating)
        XCTAssertTrue(playerView.showsFullScreenToggleButton)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenPrimary), "The window can take a Space of its own")
        XCTAssertEqual(window.title, "Clip.mp4")
        XCTAssertEqual(window.backgroundColor, .black)
        XCTAssertFalse(window.isReleasedWhenClosed, "Swift owns the window")
    }

    func testLeavingFullScreenClosesTheWindowAndLetsTheNoteKeepItsPlayer() throws {
        let playback = try makePlayback()
        let window = VideoFullScreenWindow(playback: playback)
        playback.fullScreenWindow = window
        window.showInvisibly()
        XCTAssertTrue(playback.fullScreenWindow === window)
        let playerView = try XCTUnwrap(window.contentView as? AVPlayerView)

        window.windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification, object: window))

        XCTAssertFalse(window.isVisible, "Leaving full screen closes the window back to the note")
        XCTAssertNil(playback.fullScreenWindow, "The playback lets the window go")
        XCTAssertNil(playerView.player, "The window's view lets go of the player, which the note's embed keeps")
        XCTAssertNotNil(playback.player.currentItem, "The embed's player is still there")
    }

    /// Close Tab leaves the tab behind the video alone, so ⌘W did nothing at all over a video.
    func testCommandWClosesTheVideo() throws {
        let playback = try makePlayback()
        let window = VideoFullScreenWindow(playback: playback)
        playback.fullScreenWindow = window
        window.showInvisibly()

        XCTAssertFalse(window.performKeyEquivalent(with: try letterW(with: [.command, .option])), "⌥⌘W is the menu bar's.")
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.performKeyEquivalent(with: try letterW(with: .command)))
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(playback.fullScreenWindow)
        XCTAssertNotNil(playback.player.currentItem, "The embed's player is still there")
    }

    private func letterW(with modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13))
    }
}
#endif
