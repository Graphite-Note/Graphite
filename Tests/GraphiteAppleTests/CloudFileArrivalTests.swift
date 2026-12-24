/**
 * File: CloudFileArrivalTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Pictures that are only in the cloud keep no other picture waiting, and are shown once they have arrived.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import GraphiteApple
import GraphiteTestSupport

/// A test cannot put a file into iCloud: files named "Cloud" stand in for the ones only there.
final class CloudFileArrivalTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try TemporaryVault.make(prefix: "CloudFileArrival", for: self).root
    }

    /// Downloads that end when the test says so.
    private actor HeldDownloads {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private(set) var requestCount = 0
        private var areReleased = false

        func wait() async {
            requestCount += 1
            guard !areReleased else { return }
            await withCheckedContinuation { continuation in waiting.append(continuation) }
        }

        func release() {
            areReleased = true
            for continuation in waiting { continuation.resume() }
            waiting = []
        }
    }

    private func service(downloads: HeldDownloads) -> ImageFileService {
        ImageFileService(cloudFileArrival: CloudFileArrival(isOnlyInTheCloud: { location in location.lastPathComponent.hasPrefix("Cloud") },
                                                            download: { _ in await downloads.wait() }))
    }

    private func writePicture(named name: String) throws -> URL {
        let location = directory.appendingPathComponent(name)
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return location
    }

    /// Two pictures are decoded at a time in the whole app, and four in the cloud held both places until they had arrived.
    func testPicturesInTheCloudKeepNoOtherPictureWaiting() async throws {
        let downloads = HeldDownloads()
        let service = service(downloads: downloads), limit = PreviewPixelLimit(maximumPixelDimension: 40)
        let cloudPictures = try (1...4).map { number in try writePicture(named: "Cloud \(number).png") }
        let localPicture = try writePicture(named: "Local.png")

        let arrivals = cloudPictures.map { location in Task { try await service.displayImage(at: location, limit: limit).width } }
        while await downloads.requestCount < cloudPictures.count { await Task.yield() }
        let shownWidth = try await service.displayImage(at: localPicture, limit: limit).width
        XCTAssertEqual(shownWidth, 40, "Shown while the four are still on their way.")

        await downloads.release()
        for arrival in arrivals {
            let width = try await arrival.value
            XCTAssertEqual(width, 40)
        }
    }

    func testAPictureThatCannotArriveSaysSo() async throws {
        let service = ImageFileService(cloudFileArrival: CloudFileArrival(isOnlyInTheCloud: { _ in true },
                                                                          download: { _ in throw CocoaError(.ubiquitousFileUnavailable) }))
        let location = try writePicture(named: "Cloud.png")
        do {
            _ = try await service.displayImage(at: location, limit: PreviewPixelLimit(maximumPixelDimension: 40))
            XCTFail("There is no picture to show.")
        } catch { XCTAssertEqual((error as? CocoaError)?.code, .ubiquitousFileUnavailable) }
        let width = await service.statedWidth(ofVectorPictureAt: directory.appendingPathComponent("Cloud.svg"))
        XCTAssertNil(width)
    }

    /// The note around it is built without waiting for the PDF.
    func testAnEmbeddedPDFInTheCloudIsNotWaitedFor() async throws {
        let downloads = HeldDownloads()
        let isDrawing = await service(downloads: downloads).isEmbeddedDrawingPDF(at: directory.appendingPathComponent("Cloud.pdf"))
        XCTAssertFalse(isDrawing)
        let requestCount = await downloads.requestCount
        XCTAssertEqual(requestCount, 0)
    }

    func testAFileOnTheDeviceIsReadAndAMissingOneSaysSo() async throws {
        let location = try writePicture(named: "Local.png")
        try await CloudFileArrival.live.wait(for: location)
        try await CloudFileArrival.readFirstByte(of: location)
        do {
            try await CloudFileArrival.readFirstByte(of: directory.appendingPathComponent("Missing.png"))
            XCTFail("There is no such file.")
        } catch { XCTAssertTrue(error is CocoaError) }
    }
}
