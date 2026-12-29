/**
 * File: CloudPictureThumbnailTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Tests for photos only in the cloud, shown from their provider's thumbnail without being downloaded.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
import GraphiteTestSupport
@testable import GraphiteApple

/// A test cannot put a file into iCloud: files named "Cloud" stand in for the ones only there.
final class CloudPictureThumbnailTests: XCTestCase {
    private static let pictureWidth = 40
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try TemporaryVault.make(prefix: "CloudPictureThumbnail", for: self).root
    }

    private actor Requests {
        private(set) var downloads: [String] = []
        private(set) var thumbnails: [String] = []

        func recordDownload(of location: URL) { downloads.append(location.lastPathComponent) }
        func recordThumbnail(of location: URL) { thumbnails.append(location.lastPathComponent) }
    }

    /// - Parameter thumbnailWidth: How wide the provider's thumbnails are; nil for a provider that has none.
    private func service(requests: Requests, thumbnailWidth: Int?) -> ImageFileService {
        let isOnlyInTheCloud: @Sendable (URL) -> Bool = { location in location.lastPathComponent.hasPrefix("Cloud") }
        return ImageFileService(
            cloudFileArrival: CloudFileArrival(isOnlyInTheCloud: isOnlyInTheCloud, download: { location in await requests.recordDownload(of: location) }),
            cloudPictureThumbnail: CloudPictureThumbnail(isOnlyInTheCloud: isOnlyInTheCloud, makeThumbnail: { location, _ in
                await requests.recordThumbnail(of: location)
                guard let thumbnailWidth else { throw CocoaError(.featureUnsupported) }
                return try Self.picture(width: thumbnailWidth)
            }))
    }

    private static func picture(width: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }

    private func writePicture(named name: String) throws -> URL {
        let location = directory.appendingPathComponent(name)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try Self.picture(width: Self.pictureWidth), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return location
    }

    func testAPhotoInTheCloudIsShownFromItsThumbnailAndStaysThere() async throws {
        let requests = Requests(), location = try writePicture(named: "Cloud.png")
        let shown = try await service(requests: requests, thumbnailWidth: 30).thumbnailImage(at: location, maximumPixelDimension: Self.pictureWidth)
        XCTAssertEqual(shown.width, 30, "The provider's picture, not the file's.")
        let downloads = await requests.downloads
        XCTAssertEqual(downloads, [])
    }

    func testAPhotoWithNoThumbnailOrATinyOneIsDownloaded() async throws {
        let location = try writePicture(named: "Cloud.png")
        for thumbnailWidth in [nil, 19] {
            let requests = Requests()
            let shown = try await service(requests: requests, thumbnailWidth: thumbnailWidth)
                .thumbnailImage(at: location, maximumPixelDimension: Self.pictureWidth)
            XCTAssertEqual(shown.width, Self.pictureWidth)
            let downloads = await requests.downloads
            XCTAssertEqual(downloads, ["Cloud.png"])
        }
    }

    /// The picture picker and the list under a property's field: passing a picture by downloads nothing.
    func testLookingThroughPicturesNeverDownloadsOne() async throws {
        let limit = PreviewPixelLimit(maximumPixelDimension: 1000, displayPixelWidth: Self.pictureWidth)
        func browsed(_ name: String, thumbnailWidth: Int?, requests: Requests) async throws -> Int? {
            try await service(requests: requests, thumbnailWidth: thumbnailWidth)
                .imageWithoutDownload(at: try writePicture(named: name), limit: limit, maximumCloudPixelDimension: Self.pictureWidth)?.width
        }
        let requests = Requests()
        let small = try await browsed("Cloud.png", thumbnailWidth: 5, requests: requests)
        XCTAssertEqual(small, 5, "A small thumbnail is better than a symbol.")
        let missing = try await browsed("Cloud.png", thumbnailWidth: nil, requests: requests)
        XCTAssertNil(missing, "No thumbnail: the caller's symbol.")
        let drawing = try await service(requests: requests, thumbnailWidth: 5)
            .imageWithoutDownload(at: directory.appendingPathComponent("Cloud.svg"), limit: limit, maximumCloudPixelDimension: Self.pictureWidth)
        XCTAssertNil(drawing)
        let local = try await browsed("Local.png", thumbnailWidth: 5, requests: requests)
        XCTAssertEqual(local, Self.pictureWidth, "A picture on the device is read itself.")
        let downloads = await requests.downloads
        XCTAssertEqual(downloads, [])
    }

    func testAPhotoOnTheDeviceAndADrawingInTheCloudAreReadThemselves() async throws {
        let requests = Requests(), service = service(requests: requests, thumbnailWidth: 30)
        let shown = try await service.thumbnailImage(at: try writePicture(named: "Local.png"), maximumPixelDimension: Self.pictureWidth)
        XCTAssertEqual(shown.width, Self.pictureWidth)

        let drawing = directory.appendingPathComponent("Cloud.svg")
        try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20"/></svg>"#.utf8).write(to: drawing)
        _ = try await service.thumbnailImage(at: drawing, maximumPixelDimension: Self.pictureWidth)
        let thumbnails = await requests.thumbnails, downloads = await requests.downloads
        XCTAssertEqual(thumbnails, [])
        XCTAssertEqual(downloads, ["Cloud.svg"])
    }
}
