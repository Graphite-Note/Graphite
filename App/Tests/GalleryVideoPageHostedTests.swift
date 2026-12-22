/**
 * File: GalleryVideoPageHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Hosted tests of a video among the pages of the picture viewer of the phone and the iPad: the viewer turns
 *              from a picture to the video, which plays while it is the page shown, pauses when a picture is turned to,
 *              and lets its player go when the viewer closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(iOS)
import AVFoundation
import AVKit
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// Asked 2026-12-09: a video shown full screen swipes on to the note's other pictures and videos, as its pictures do.
@MainActor
final class GalleryVideoPageHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTheViewerTurnsFromAPictureToAVideoThatPlaysWhileShownPausesWhenTurnedFromAndIsLetGoOnClosing() async throws {
        let folder = try TemporaryVault.make(prefix: "GalleryVideo", for: self).root
        let firstPicture = folder.appendingPathComponent("first.png")
        let lastPicture = folder.appendingPathComponent("last.png")
        try Self.pictureData(color: .systemBlue).write(to: firstPicture)
        try Self.pictureData(color: .systemOrange).write(to: lastPicture)
        let clip = try await Self.makeMovie(at: folder.appendingPathComponent("clip.mp4"), seconds: 3)
        let clipIsPlayable = try await AVURLAsset(url: clip).load(.isPlayable)
        XCTAssertTrue(clipIsPlayable, "The clip made for the test plays")
        let clipPoster = await EmbeddedVideoPosters.shared.poster(for: clip)
        XCTAssertEqual(clipPoster.availability, .playable, "The clip's poster is read")

        let gallery = PictureGallery(opening: .init(path: nil, fileLocation: firstPicture, noteLocation: nil))
        gallery.takeNotePictures([firstPicture, clip, lastPicture].map { location in .init(path: nil, fileLocation: location, noteLocation: nil) })
        XCTAssertEqual(gallery.pictures.map(\.isVideo), [false, true, false])
        var closed = false
        let viewer = PictureGalleryView(gallery: gallery) { closed = true }
        let controller = try host(viewer)
        viewer.picturesDidChange()
        viewer.frame = controller.view.bounds
        viewer.layoutIfNeeded()

        // The video is the next page, made ahead with its poster, and does not play while the picture shows.
        var videoPage: GalleryVideoPage?
        try await waitUntil("the video's page is made beside the picture") {
            videoPage = self.descendants(of: viewer, matching: GalleryVideoPage.self).first
            return videoPage != nil
        }
        let page = try XCTUnwrap(videoPage)
        XCTAssertNil(page.playback, "A video page beside the one shown has no player yet")

        viewer.turnPage(by: 1)
        XCTAssertEqual(gallery.currentIndex, 1)
        // The page plays its video once it is the one shown. AVFoundation's file player fails to play (-12843) in a process
        // that hosts tests, so whether frames run was checked by hand on simulators; the test checks what the page does.
        try await waitUntil("the video's page makes its player once it is the page shown", timeoutSeconds: 10) { page.playback != nil }
        XCTAssertTrue(page.isCurrent)
        XCTAssertTrue(page.subviews.contains { subview in subview.next is AVPlayerViewController }, "The system's player, with its controls, shows the video")
        let player = try XCTUnwrap(page.playback?.player)

        viewer.turnPage(by: 1)
        XCTAssertEqual(gallery.currentIndex, 2)
        XCTAssertFalse(page.isCurrent, "Turned away from, the video's page stops playing")
        XCTAssertEqual(player.rate, 0, "and its player is paused")

        viewer.turnPage(by: -1)
        XCTAssertTrue(page.isCurrent, "Turned back to, it plays again")
        try await waitUntil("in the same player") { page.playback?.player === player }

        // Closed on the video, the viewer lets the page's player go; the video plays on in the note, as one left full screen does.
        viewer.closeToNote()
        XCTAssertNil(page.playback, "Closing the viewer lets the video's player go")
        XCTAssertFalse(page.isCurrent)
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { closed }
    }

    /// The device turned, or its window resized: the picture shown stays the one shown, whichever it is of the note's.
    func testANewSizeKeepsThePictureShown() async throws {
        let folder = try TemporaryVault.make(prefix: "GalleryTurned", for: self).root
        let pictures = (1...5).map { number in folder.appendingPathComponent("picture \(number).png") }
        for picture in pictures { try Self.pictureData(color: .systemBlue).write(to: picture) }
        for (shownIndex, shownPicture) in pictures.enumerated() {
            let gallery = PictureGallery(opening: .init(path: nil, fileLocation: shownPicture, noteLocation: nil))
            gallery.takeNotePictures(pictures.map { location in .init(path: nil, fileLocation: location, noteLocation: nil) })
            let viewer = PictureGalleryView(gallery: gallery) {}
            _ = try host(viewer)
            for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390), CGSize(width: 390, height: 844)] {
                viewer.frame = CGRect(origin: .zero, size: size)
                viewer.layoutIfNeeded()
                XCTAssertEqual(gallery.currentIndex, shownIndex, "At \(size)")
            }
            window?.isHidden = true
        }
    }

    // MARK: Helpers

    private func host(_ viewer: PictureGalleryView) throws -> UIViewController {
        let controller = UIViewController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.addSubview(viewer)
        self.window = window
        return controller
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in
            ((child as? View).map { matchingChild in [matchingChild] } ?? []) + descendants(of: child, matching: type)
        }
    }

    private static func pictureData(color: UIColor) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).pngData { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
    }

    /// H.264 video of grey frames, 320 x 180 at 30 frames a second, without sound.
    private static func makeMovie(at location: URL, seconds: Int) async throws -> URL {
        let width = 320, height = 180
        let writer = try AVAssetWriter(outputURL: location, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let receiver = writer.inputReceiver(for: input)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for frameIndex in 0..<(30 * seconds) {
            var pixelBuffer: CVPixelBuffer?
            guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pixelBuffer) == kCVReturnSuccess, let pixelBuffer else {
                throw GraphiteError.unavailable("No pixel buffer.")
            }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) {
                memset(baseAddress, Int32(frameIndex % 256), CVPixelBufferGetDataSize(pixelBuffer))
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            let timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: CMTime(value: CMTimeValue(frameIndex), timescale: 30),
                                            decodeTimeStamp: .invalid)
            // Nothing else holds the frame, so handing it over unchecked is safe.
            nonisolated(unsafe) let frame = try CMSampleBuffer(imageBuffer: pixelBuffer, formatDescription: CMVideoFormatDescription(imageBuffer: pixelBuffer),
                                                               sampleTiming: timing)
            while try !receiver.appendImmediately(CMReadySampleBuffer(unsafeBuffer: frame)) { await Task.yield() }
        }
        receiver.finish()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return location
    }
}
#endif
