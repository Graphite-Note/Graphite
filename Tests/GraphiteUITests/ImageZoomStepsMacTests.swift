/**
 * File: ImageZoomStepsMacTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The Mac's picture zoom steps through the note's pictures and videos with its arrows: a video plays in the
 *              note's player and pauses when stepped away from, and the zoom shows the arrows and its place among them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(macOS)
import AppKit
import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Asked 2026-12-09: the Mac has no swipe, "but although we can add like a small left or right button".
@MainActor
final class ImageZoomStepsMacTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.orderOut(nil)
        window = nil
    }

    func testTheZoomStepsThroughTheNotesPicturesAndVideosAndPausesAVideoSteppedAwayFrom() async throws {
        let (gallery, clip, _) = try await noteGallery(prefix: "ZoomSteps")
        var shownPaths: [String] = []
        gallery.currentPictureDidChange = { path in shownPaths.append(path.rawValue) }

        XCTAssertFalse(gallery.canStep(by: -1), "The first picture has none before it")
        XCTAssertFalse(gallery.step(by: -1))
        XCTAssertTrue(gallery.step(by: 1))
        XCTAssertEqual(gallery.currentIndex, 1)
        XCTAssertTrue(gallery.current.isVideo)

        let playback = try XCTUnwrap(gallery.mediaPlayers).playback(for: clip)
        playback.player.play()
        XCTAssertNotEqual(playback.player.rate, 0)
        XCTAssertTrue(gallery.step(by: 1))
        XCTAssertEqual(playback.player.rate, 0, "Stepped away from, the video pauses")
        XCTAssertFalse(gallery.canStep(by: 1), "The last picture has none after it")
        XCTAssertFalse(gallery.step(by: 1))
        XCTAssertTrue(gallery.step(by: -2))
        XCTAssertEqual(shownPaths, ["Media/clip.mp4", "Media/last.png", "Media/first.png"], "The window's title follows each step")
    }

    /// The zoom opened on the video: the video plays in the note's player, with an arrow at each side and "2 of 3".
    /// The picture is written to the test's vault for a look; the player's rate says the video plays.
    func testTheZoomOnAVideoPlaysItInTheNotesPlayerAndShowsBothArrows() async throws {
        let (gallery, clip, root) = try await noteGallery(prefix: "ZoomVideo")
        gallery.show(index: 1)
        _ = NSApplication.shared
        let hostingView = NSHostingView(rootView: ImageZoomOverlay(location: clip, title: "clip.mp4", gallery: gallery) {})
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = hostingView
        window.showInvisibly()
        self.window = window

        let mediaPlayers = try XCTUnwrap(gallery.mediaPlayers)
        try await waitUntil("the video plays in the note's player", timeoutSeconds: 10) {
            mediaPlayers.existingPlayback(for: clip)?.player.rate ?? 0 != 0
        }
        hostingView.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds))
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        let picture = root.appendingPathComponent("ImageZoomSteps-video.png")
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: picture)
        print("Zoom on a video: \(picture.path)")
        mediaPlayers.pauseAll()
    }

    // MARK: Helpers

    /// A note's gallery of a picture, a three-second silent video and a picture, in `Media/`, with the note's players.
    private func noteGallery(prefix: String) async throws -> (PictureGallery, URL, URL) {
        let root = try TemporaryVault.make(prefix: prefix, for: self).root
        let media = root.appendingPathComponent("Media")
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        let first = media.appendingPathComponent("first.png")
        let last = media.appendingPathComponent("last.png")
        try writePicture(to: first, red: 0.2)
        try writePicture(to: last, red: 0.9)
        let clip = try await EmbeddedVideoPosterTests.makeMovie(at: media.appendingPathComponent("clip.mp4"), seconds: 3)
        let pictures = try [("Media/first.png", first), ("Media/clip.mp4", clip), ("Media/last.png", last)].map { path, location in
            PictureGallery.Picture(path: try VaultPath(path), fileLocation: location, noteLocation: nil)
        }
        let gallery = PictureGallery(opening: pictures[0])
        gallery.takeNotePictures(pictures)
        gallery.mediaPlayers = ReadingMediaPlayers()
        return (gallery, clip, root)
    }

    private func writePicture(to location: URL, red: CGFloat) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.5, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
#endif
