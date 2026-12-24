/**
 * File: EmbeddedVideoMenuTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A video embed's menu offers Play and Open in Full Screen, and for a file a cloud keeps, Download or
 *              Offload and Keep Downloaded; inside a Live Preview block, the block's menu opened on the video starts
 *              with them, where a long press on the iPhone once offered only Edit Source; on the Mac a secondary click
 *              on a played video reaches the video's menu rather than AVKit's.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import AVFoundation
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class EmbeddedVideoMenuTests: XCTestCase {
    func testAVideoOffersDownloadOrOffloadOnlyWhenACloudKeepsIt() {
        XCTAssertEqual(EmbeddedVideoCommand.offered(isInCloud: false, needsDownload: false, keepsDownloads: true), [.play, .openInFullScreen],
                       "A vault kept only on this device has nothing to download or offload")
        XCTAssertEqual(EmbeddedVideoCommand.offered(isInCloud: true, needsDownload: true, keepsDownloads: true),
                       [.play, .openInFullScreen, .download, .keepDownloaded], "Only the cloud has it: Download")
        XCTAssertEqual(EmbeddedVideoCommand.offered(isInCloud: true, needsDownload: false, keepsDownloads: true),
                       [.play, .openInFullScreen, .offload, .keepDownloaded], "Downloaded: Offload, which never deletes")
        XCTAssertEqual(EmbeddedVideoCommand.offered(isInCloud: true, needsDownload: false, keepsDownloads: false),
                       [.play, .openInFullScreen, .offload], "Outside an open vault nothing remembers a kept video")
    }

    func testAVideoThatCouldNotBeDownloadedSaysSo() {
        XCTAssertEqual(EmbeddedMediaPlayer.cloudOnlyWords(cloudName: "iCloud", downloadFailed: false), "In iCloud")
        XCTAssertEqual(EmbeddedMediaPlayer.cloudOnlyWords(cloudName: "iCloud", downloadFailed: true), "Couldn't download it from iCloud")
    }

    func testTheBlocksMenuListsWhatTheVideoCanDoNow() {
        var state = EmbeddedVideoMenuState(isInCloud: true, needsDownload: true, keepsDownloads: true, isKeptDownloaded: false,
                                           transfer: nil, isPlaying: false)
        XCTAssertEqual(state.blockMenuItems(perform: { _ in }).map(\.title), ["Play", "Open in Full Screen", "Download", "Keep Downloaded"])
        XCTAssertTrue(state.blockMenuItems(perform: { _ in }).allSatisfy(\.isEnabled))

        state.transfer = .downloading
        let downloading = state.blockMenuItems(perform: { _ in })
        XCTAssertEqual(downloading.filter(\.isEnabled).map(\.title), ["Keep Downloaded"], "Nothing else while it downloads")

        state = EmbeddedVideoMenuState(isInCloud: true, needsDownload: false, keepsDownloads: true, isKeptDownloaded: true,
                                       transfer: nil, isPlaying: true)
        let playing = state.blockMenuItems(perform: { _ in })
        XCTAssertEqual(playing.map(\.title), ["Play", "Open in Full Screen", "Offload", "Keep Downloaded"])
        XCTAssertFalse(playing[0].isEnabled, "Play is not offered again while it plays")
        XCTAssertEqual(playing.filter(\.isChosen).map(\.title), ["Keep Downloaded"], "A kept video shows the switch on")
    }

    func testChoosingAnItemOfTheBlocksMenuPerformsThatCommand() {
        let state = EmbeddedVideoMenuState(isInCloud: true, needsDownload: false, keepsDownloads: true, isKeptDownloaded: false,
                                           transfer: nil, isPlaying: false)
        var performed: [EmbeddedVideoCommand] = []
        for item in state.blockMenuItems(perform: { command in performed.append(command) }) { item.action?() }
        XCTAssertEqual(performed, [.play, .openInFullScreen, .offload, .keepDownloaded])
    }

    func testTheBlocksMenuOpenedOnAVideoStartsWithTheVideosCommands() {
        let context = RenderedBlockMenuContext()
        context.itemsAtPoint = { _ in [RenderedBlockMenuItem(title: "Copy Table")] }
        let video = UUID()
        context.videoMenus.setFrame(CGRect(x: 0, y: 40, width: 320, height: 180), of: video)
        context.videoMenus.setItems({ [RenderedBlockMenuItem(title: "Play"), RenderedBlockMenuItem(title: "Offload")] }, of: video)

        XCTAssertEqual(context.items(at: CGPoint(x: 160, y: 130)).map(\.title), ["Play", "Offload", "Copy Table"],
                       "On the video: its commands, then the block's own")
        XCTAssertEqual(context.items(at: CGPoint(x: 160, y: 10)).map(\.title), ["Copy Table"], "Beside it: the block's own only")

        context.videoMenus.remove(video)
        XCTAssertEqual(context.items(at: CGPoint(x: 160, y: 130)).map(\.title), ["Copy Table"], "A video gone from the block is not offered")
    }

    /// The menu offers Play on a paused or finished video: on one played to its end, Play starts it again.
    func testPlayOnAVideoPlayedToItsEndStartsItAgain() async throws {
        let folder = try TemporaryVault.make(prefix: "EmbeddedVideoMenu", for: self).root
        // A movie without sound, as every video of these tests.
        let movie = try await EmbeddedVideoPosterTests.makeMovie(at: folder.appendingPathComponent("Clip.mp4"), seconds: 2)
        let playback = EmbeddedMediaPlayback(location: movie)
        let item = try XCTUnwrap(playback.player.currentItem)
        try await waitUntil("the clip is ready") { item.status == .readyToPlay }

        playback.player.seek(to: CMTime(seconds: 1, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
        try await waitUntil("half way") { abs(playback.player.currentTime().seconds - 1) < 0.01 }
        playback.startOverIfFinished()
        XCTAssertEqual(playback.player.currentTime().seconds, 1, accuracy: 0.01, "A video paused half way goes on from there")

        playback.player.seek(to: item.duration, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
        try await waitUntil("at its end") { playback.player.currentTime() >= item.duration }
        playback.startOverIfFinished()
        try await waitUntil("back at the start") { playback.player.currentTime() == .zero }
    }

    #if os(macOS)
    /// The embed itself, inside a block's view: it tells the block where it is drawn and what it offers, so the block's
    /// menu (the long press on the iPhone and the iPad, the secondary click on the Mac) offers the video's commands.
    func testAVideoEmbedInABlockPutsItsCommandsInTheBlocksMenu() async throws {
        // No file is there, so nothing can be heard; the poster says the file can be tried.
        let location = try TemporaryVault.make(prefix: "EmbeddedVideoMenu", for: self).root.appendingPathComponent("Clip.mp4")
        let context = RenderedBlockMenuContext()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VStack(spacing: 0) {
            Color.clear.frame(height: 40)
            EmbeddedMediaPlayer(location: location).frame(width: 480, height: 270)
        }
        .environment(\.renderedBlockMenuContext, context)
        .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName)))
        window.showInvisibly()
        defer { window.close() }

        try await waitUntil("the block's menu offers the video's commands on the video") {
            context.items(at: CGPoint(x: 240, y: 175)).map(\.title) == ["Play", "Open in Full Screen"]
        }
        XCTAssertEqual(context.items(at: CGPoint(x: 240, y: 20)).map(\.title), [], "Above the video, nothing of it")
    }

    /// A video played once shows AVKit's player, which answered a secondary click over a paused frame with its own menu
    /// (Copy Image, Copy Subject): the click now goes to the video's menu, and a plain click still to AVKit's controls.
    func testASecondaryClickOnAPlayedVideoGoesToTheVideosMenuNotAVKits() {
        let hostView = SystemVideoPlayerHostView(player: EmbeddedMediaPlayback(location: URL(fileURLWithPath: "/nonexistent/Clip.mp4")).player)
        hostView.frame = NSRect(x: 0, y: 0, width: 320, height: 180)
        hostView.layout()
        let middle = NSPoint(x: 160, y: 90)
        func event(_ type: NSEvent.EventType, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: middle, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: 1)
        }

        hostView.currentEvent = { event(.rightMouseDown) }
        XCTAssertTrue(hostView.hitTest(middle) === hostView, "A right-click is the host's, which has no menu of its own and passes it on")
        hostView.currentEvent = { event(.leftMouseDown, .control) }
        XCTAssertTrue(hostView.hitTest(middle) === hostView, "So is a Control-click")
        hostView.currentEvent = { event(.leftMouseDown) }
        let hitByClick = hostView.hitTest(middle)
        XCTAssertNotNil(hitByClick)
        XCTAssertFalse(hitByClick === hostView, "A click still reaches AVKit's view and its controls")
        XCTAssertNil(hostView.menu, "The host adds no menu of its own")
    }
    #endif
}
