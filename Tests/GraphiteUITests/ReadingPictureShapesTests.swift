/**
 * File: ReadingPictureShapesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The shape of a reading view's picture, known from its file's header before its pixels: the room kept for it,
 *              a file changed since, and a file that is no picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import XCTest
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class ReadingPictureShapesTests: XCTestCase {
    private func writePicture(width: Int, height: Int, to location: URL) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    func testAPictureIsKnownByItsHeaderAndReadAgainWhenItsFileChanged() throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        let location = vault.root.appendingPathComponent("Photo.png")
        let shapes = ReadingPictureShapes()
        XCTAssertNil(shapes.aspectRatio(of: location))

        try writePicture(width: 300, height: 100, to: location)
        shapes.read(location)
        XCTAssertEqual(try XCTUnwrap(shapes.aspectRatio(of: location)), 3, accuracy: 0.01)

        try writePicture(width: 100, height: 400, to: location)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: location.path)
        shapes.read(location)
        XCTAssertEqual(try XCTUnwrap(shapes.aspectRatio(of: location)), 0.25, accuracy: 0.01)
    }

    func testAFileThatIsNoPictureHasNoShape() throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", files: ["Broken.png": "not a picture"], for: self)
        let shapes = ReadingPictureShapes()
        shapes.read(vault.root.appendingPathComponent("Broken.png"))
        XCTAssertNil(shapes.aspectRatio(of: vault.root.appendingPathComponent("Broken.png")))
    }

    /// The room is the picture's own: the text under it does not move when the picture arrives.
    func testThePlaceholderTakesThePicturesRoom() {
        func height(_ aspectRatio: CGFloat?) -> CGFloat {
            let host = NSHostingController(rootView: ReadingPicturePlaceholder(aspectRatio: aspectRatio, displaySize: nil).frame(width: 600))
            return host.sizeThatFits(in: CGSize(width: 600, height: 10_000)).height
        }
        XCTAssertEqual(height(3), 200, accuracy: 1)
        XCTAssertEqual(height(1.5), 400, accuracy: 1)
        XCTAssertEqual(height(nil), 60, accuracy: 1)
    }
}
