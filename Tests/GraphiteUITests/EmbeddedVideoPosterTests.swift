/**
 * File: EmbeddedVideoPosterTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A video embed's poster is read once per version of its file and kept for the views made again for it, which
 *              then have its picture and shape in their first frame.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import AVFoundation
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class EmbeddedVideoPosterTests: XCTestCase {
    /// A portrait clip, so its shape differs from the 16:9 box an embed starts as.
    private static let width = 180
    private static let height = 320

    func testAPosterIsReadOncePerVersionOfTheFile() async throws {
        let folder = try TemporaryVault.make(prefix: "VideoPoster", for: self).root
        let clip = try await Self.makeMovie(at: folder.appendingPathComponent("Clip.mp4"), seconds: 2)
        let posters = EmbeddedVideoPosters()
        XCTAssertNil(posters.lastPoster(for: clip), "Nothing is kept before the file is read")

        let poster = await posters.poster(for: clip)
        XCTAssertEqual(poster.availability, .playable)
        XCTAssertEqual(poster.aspectRatio, CGFloat(Self.width) / CGFloat(Self.height), accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(poster.durationSeconds), 2, accuracy: 0.1)
        let image = try XCTUnwrap(poster.image, "A frame of the clip is the poster")
        XCTAssertLessThanOrEqual(max(image.width, image.height), Int(EmbeddedVideoPosters.maximumPixelDimension))

        // The same file again: the kept poster, not a second read.
        let keptPoster = await posters.poster(for: clip)
        XCTAssertTrue(keptPoster.image === image, "An unchanged file is not read again")
        XCTAssertTrue(posters.lastPoster(for: clip)?.image === image)

        // The file replaced by a longer recording: read again.
        try FileManager.default.removeItem(at: clip)
        _ = try await Self.makeMovie(at: clip, seconds: 3)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: clip.path)
        let changedPoster = await posters.poster(for: clip)
        XCTAssertFalse(changedPoster.image === image, "A changed file is read again")
        XCTAssertEqual(try XCTUnwrap(changedPoster.durationSeconds), 3, accuracy: 0.1)
    }

    func testAFileTheSystemCannotPlayIsUnplayableAndALocalFileIsNotInICloud() async throws {
        let folder = try TemporaryVault.make(prefix: "VideoPoster", for: self).root
        let damaged = folder.appendingPathComponent("Damaged.mp4")
        try Data((0..<4_000).map { index in UInt8(truncatingIfNeeded: index &* 37) }).write(to: damaged)
        let poster = await EmbeddedVideoPosters().poster(for: damaged)
        XCTAssertEqual(poster.availability, .unplayable)
        XCTAssertNil(poster.image)
        XCTAssertFalse(EmbeddedMediaDownload.isNotDownloaded(damaged), "A file outside iCloud is never taken for one only iCloud has")
    }

    #if os(macOS)
    /// An embed's view made again, as Live Preview makes one when the cursor leaves its line or it scrolls back into view,
    /// is the video's shape from its first frame: it started as a 16:9 box, then changed height once the file was read.
    func testAViewMadeAgainHasTheVideosShapeInItsFirstFrame() async throws {
        let folder = try TemporaryVault.make(prefix: "VideoPoster", for: self).root
        let clip = try await Self.makeMovie(at: folder.appendingPathComponent("Portrait.mp4"), seconds: 1)
        let columnWidth: CGFloat = 300
        func firstFrameHeight() -> CGFloat {
            let hosting = NSHostingView(rootView: EmbeddedMediaPlayer(location: clip).frame(width: columnWidth))
            return hosting.fittingSize.height
        }
        let unreadHeight = firstFrameHeight()
        XCTAssertEqual(unreadHeight, columnWidth * 9 / 16, accuracy: 1, "Before the file is read, the box is 16:9")

        _ = await EmbeddedVideoPosters.shared.poster(for: clip)
        XCTAssertEqual(firstFrameHeight(), columnWidth * CGFloat(Self.height) / CGFloat(Self.width), accuracy: 1,
                       "Made again, the view is the clip's shape at once")
    }
    #endif

    /// H.264 video of noise at `width` x `height`, 30 frames a second.
    private static func makeMovie(at location: URL, seconds: Int) async throws -> URL {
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
            if let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) { arc4random_buf(baseAddress, CVPixelBufferGetDataSize(pixelBuffer)) }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            let timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: CMTime(value: CMTimeValue(frameIndex), timescale: 30), decodeTimeStamp: .invalid)
            // Nothing else holds the frame, so handing it over unchecked is safe.
            nonisolated(unsafe) let frame = try CMSampleBuffer(imageBuffer: pixelBuffer, formatDescription: CMVideoFormatDescription(imageBuffer: pixelBuffer), sampleTiming: timing)
            while try !receiver.appendImmediately(CMReadySampleBuffer(unsafeBuffer: frame)) { await Task.yield() }
        }
        receiver.finish()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return location
    }
}
