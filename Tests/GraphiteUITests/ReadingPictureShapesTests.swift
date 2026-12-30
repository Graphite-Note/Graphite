/**
 * File: ReadingPictureShapesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The shape of a reading view's picture, known from its file's header before its pixels: the room kept for it,
 *              a file changed since, and a file that is no picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import XCTest
import ImageIO
import SwiftUI
@testable import Textual
import UniformTypeIdentifiers
import GraphiteCore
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

    /// Two pictures side by side (`![[a.jpg|300]] ![[b.jpg|300]]`) moved the text under them by up to 209 points as they came.
    func testAPictureInsideALineKeepsItsRoomUntilItIsDecoded() async throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        let location = vault.root.appendingPathComponent("Beside.png")
        try writePicture(width: 400, height: 300, to: location)
        let loader = VaultImageLoader(root: vault.root, displayScale: 2, iconPictures: nil)
        let colors = ColorEnvironmentValues(colorScheme: .light, colorSchemeContrast: .standard)
        let sized = PreviewImageFragment.url(for: location, displaySize: EmbedDisplaySize(width: 200, height: nil), version: 0)
        XCTAssertNil(loader.readyAttachment(for: sized, text: "Beside", environment: colors), "Its shape is not read yet.")

        ReadingPictureShapes.shared.read(location)
        let room = try XCTUnwrap(loader.readyAttachment(for: sized, text: "Beside", environment: colors))
        XCTAssertNil(loader.readyAttachment(for: PreviewImageFragment.url(for: location, displaySize: nil, version: 0), text: "Beside", environment: colors))
        let picture = try await loader.attachment(for: sized, text: "Beside", environment: colors)
        for (width, scale) in [(nil, 1), (120, 1), (nil, 1.5)] as [(CGFloat?, CGFloat)] {
            let proposal = ProposedViewSize(width: width, height: nil), text = TextEnvironmentValues(attachmentScale: scale)
            XCTAssertEqual(room.sizeThatFits(proposal, in: text).height, picture.sizeThatFits(proposal, in: text).height, accuracy: 0.5)
            XCTAssertEqual(room.sizeThatFits(proposal, in: text).width, picture.sizeThatFits(proposal, in: text).width, accuracy: 0.5)
        }
    }

    func testThePicturesAroundOneShownAreDecodedAhead() async throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        func block(_ number: Int) throws -> RenderedBlock {
            let location = vault.root.appendingPathComponent("Ahead \(number).png")
            try writePicture(width: 40, height: 30, to: location)
            // The fifth is not on the device: nothing is known of its shape.
            if number != 5 { ReadingPictureShapes.shared.read(location) }
            return .image(id: number, path: try VaultPath("Ahead \(number).png"), location: location, displaySize: nil, version: 0)
        }
        let blocks = try (0..<8).map(block)
        let callout = RenderedBlock.callout(id: 20, type: "note", title: "", folding: .notFoldable, body: Array(blocks[3...]))
        let ahead = ReadingPicturesAhead()
        ahead.showNote(Array(blocks[..<3]) + [callout])
        XCTAssertEqual(ahead.neighbors(ofBlockWithIdentifier: blocks[3].id).map(\.blockIdentifier), [4, 2, 5, 1].map { number in blocks[number].id })
        XCTAssertEqual(ahead.neighbors(ofBlockWithIdentifier: blocks[0].id).map(\.blockIdentifier), [1, 2].map { number in blocks[number].id })
        XCTAssertEqual(ahead.neighbors(ofBlockWithIdentifier: "another"), [])

        await ahead.decodeNeighbors(ofBlockWithIdentifier: blocks[3].id) { _ in 40 }
        let decoded = (0..<8).filter { number in
            ReadingImageCache.shared.lastThumbnail(for: vault.root.appendingPathComponent("Ahead \(number).png"), kind: .block, displayPixelWidth: 40) != nil
        }
        XCTAssertEqual(decoded, [1, 2, 4])
    }
}
