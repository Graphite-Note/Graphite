/**
 * File: ReadingPictureShapesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The shape of a reading view's picture, known from its file's header before its pixels: the room kept for it,
 *              a file changed since, and a file that is no picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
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
        let picture = try await loader.attachment(for: sized, text: "Beside", environment: colors)
        for (width, scale) in [(nil, 1), (120, 1), (nil, 1.5)] as [(CGFloat?, CGFloat)] {
            let proposal = ProposedViewSize(width: width, height: nil), text = TextEnvironmentValues(attachmentScale: scale)
            XCTAssertEqual(room.sizeThatFits(proposal, in: text).height, picture.sizeThatFits(proposal, in: text).height, accuracy: 0.5)
            XCTAssertEqual(room.sizeThatFits(proposal, in: text).width, picture.sizeThatFits(proposal, in: text).width, accuracy: 0.5)
        }
    }

    /// `![[a.jpg]] ![[b.jpg]]` gives no width: the picture is as wide as it is decoded, which its file's header tells.
    func testAPictureInsideALineWithoutAWidthKeepsItsRoomToo() async throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        let loader = VaultImageLoader(root: vault.root, displayScale: 2, iconPictures: nil)
        let colors = ColorEnvironmentValues(colorScheme: .light, colorSchemeContrast: .standard), text = TextEnvironmentValues()
        // Smaller than a picture inside a line is decoded at, larger, and a long screenshot.
        for (width, height) in [(400, 300), (4_000, 3_000), (600, 5_000)] {
            let location = vault.root.appendingPathComponent("\(width).png")
            try writePicture(width: width, height: height, to: location)
            ReadingPictureShapes.shared.read(location)
            let address = PreviewImageFragment.url(for: location, displaySize: nil, version: 0)
            let room = try XCTUnwrap(loader.readyAttachment(for: address, text: "", environment: colors))
            let picture = try await loader.attachment(for: address, text: "", environment: colors)
            for offeredWidth in [nil, 700] as [CGFloat?] {
                let proposal = ProposedViewSize(width: offeredWidth, height: nil)
                XCTAssertEqual(room.sizeThatFits(proposal, in: text).width, picture.sizeThatFits(proposal, in: text).width, accuracy: 1.5)
                XCTAssertEqual(room.sizeThatFits(proposal, in: text).height, picture.sizeThatFits(proposal, in: text).height, accuracy: 6)
            }
        }
        let drawing = vault.root.appendingPathComponent("Drawing.svg")
        XCTAssertNil(ReadingPictureShapes.shared.inlinePixelWidth(of: drawing), "An SVG states its width itself.")
    }

    /// The phone's grid (`![[a.jpg]] ![[b.jpg]]`) decodes squares: its pictures decoded as wide as the column were made twice.
    func testTheTilesOfAGridAreDecodedAheadAsTiles() async throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        let pictures = try (0..<4).map { number in
            let location = vault.root.appendingPathComponent("Tile \(number).png")
            try writePicture(width: 400, height: 300, to: location)
            ReadingPictureShapes.shared.read(location)
            return PictureGridPicture(path: try VaultPath("Tile \(number).png"), location: location, version: 0)
        }
        let grid = RenderedBlock.pictureRow(id: 1, pictures: Array(pictures[1...2]))
        func single(_ identifier: Int, _ picture: PictureGridPicture) -> RenderedBlock {
            .image(id: identifier, path: picture.path, location: picture.location, displaySize: nil, version: 0)
        }
        let before = single(0, pictures[0]), after = single(2, pictures[3])
        let ahead = ReadingPicturesAhead()
        ahead.showNote([before, grid, after])
        ahead.columnWidth = 204
        XCTAssertEqual(ahead.neighbors(ofBlockWithIdentifier: grid.id).map(\.blockIdentifier), [after.id, before.id])

        await ahead.decodeNeighbors(ofBlockWithIdentifier: before.id, displayScale: 1) { _ in 40 }
        for picture in pictures[1...2] {
            XCTAssertNotNil(ReadingImageCache.shared.lastThumbnail(for: picture.location, kind: .tile, displayPixelWidth: 200), "Two squares of 100 points.")
            XCTAssertNil(ReadingImageCache.shared.lastThumbnail(for: picture.location, kind: .block, displayPixelWidth: 40))
        }
    }

    /// Photos inside a line appeared late, one by one, each decoded only once its text was on screen.
    func testPicturesInsideALineOfTextAreDecodedAheadAsTheirTextAsksForThem() async throws {
        let vault = try TemporaryVault.make(prefix: "PictureShapes", for: self)
        func address(_ name: String, width: Double?) throws -> URL {
            let location = vault.root.appendingPathComponent(name)
            try writePicture(width: 400, height: 300, to: location)
            ReadingPictureShapes.shared.read(location)
            return PreviewImageFragment.url(for: location, displaySize: width.map { width in EmbedDisplaySize(width: width, height: nil) }, version: 0)
        }
        func text(_ identifier: Int, _ addresses: [URL]) -> RenderedBlock {
            let pictures = addresses.map { address in "![](\(GraphiteOpenLink.markdownDestination(address)))" }
            return .markdown(id: identifier, text: "Words " + pictures.joined(separator: " "))
        }
        let first = try address("First.png", width: nil), sized = try address("Sized (1).png", width: 50)
        let unsized = try address("Unsized.png", width: nil)
        let ahead = ReadingPicturesAhead()
        ahead.showNote([text(0, [first]), .markdown(id: 1, text: "No picture, [a link](https://example.com)."), text(2, [sized, unsized])])
        let neighbors = ahead.neighbors(ofBlockWithIdentifier: text(0, []).id)
        XCTAssertEqual(neighbors.map(\.location.lastPathComponent), ["Sized (1).png", "Unsized.png"])
        XCTAssertEqual(neighbors.map(\.displaySize?.width), [50, nil])

        await ahead.decodeNeighbors(ofBlockWithIdentifier: text(0, []).id, displayScale: 2, zoomScale: 1.5) { _ in 40 }
        // Made at the width the text's own loader asks for: at another, the text would decode it once more.
        let loader = VaultImageLoader(root: vault.root, displayScale: 2, zoomScale: 1.5, iconPictures: nil)
        XCTAssertEqual(loader.displayPixelWidth(for: sized), 150, "50 points, one and a half times as large, two pixels a point.")
        for picture in [sized, unsized] {
            let thumbnail = ReadingImageCache.shared.lastThumbnail(for: URL(fileURLWithPath: picture.path), kind: .inline,
                                                                   displayPixelWidth: loader.displayPixelWidth(for: picture))
            XCTAssertNotNil(thumbnail, "\(picture.lastPathComponent) is decoded.")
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

        await ahead.decodeNeighbors(ofBlockWithIdentifier: blocks[3].id, displayScale: 1) { _ in 40 }
        let decoded = (0..<8).filter { number in
            ReadingImageCache.shared.lastThumbnail(for: vault.root.appendingPathComponent("Ahead \(number).png"), kind: .block, displayPixelWidth: 40) != nil
        }
        XCTAssertEqual(decoded, [1, 2, 4])
    }
}
