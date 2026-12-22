/**
 * File: CanvasGroupBackgroundsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A canvas group's background picture follows its file when the file changes (HUNT-108), and a
 *              repeated one is drawn only where it is in view.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/11/2026
 */

import XCTest
import ImageIO
import UniformTypeIdentifiers
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class CanvasGroupBackgroundsTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "CanvasGroupBackgrounds", for: self).root
    }

    private func writePNG(width: Int, height: Int, named name: String) throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(directory.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func group(background: String) -> CanvasNode {
        CanvasNode(id: "group", content: .group(label: "Group", background: background, backgroundStyle: .cover), frame: CGRect(x: 0, y: 0, width: 400, height: 300))
    }

    func testAGroupShowsThePictureItsFileHasNowAfterTheFileChanged() async throws {
        try writePNG(width: 40, height: 30, named: "Background.png")
        let backgrounds = CanvasGroupBackgrounds()
        let nodes = [group(background: "Background.png")]
        await backgrounds.load(for: nodes, root: directory)
        let firstImage = try XCTUnwrap(backgrounds.images["Background.png"])
        XCTAssertEqual(firstImage.width, 40)

        try writePNG(width: 80, height: 60, named: "Background.png")
        await backgrounds.load(for: nodes, root: directory)

        XCTAssertEqual(try XCTUnwrap(backgrounds.images["Background.png"]).width, 80, "The new file is decoded, not the picture kept from before.")
    }

    /// Every tile of the whole group was drawn in every frame of a pan: 94,000 for this one.
    func testARepeatedPictureHasTilesOnlyWhereTheGroupIsInView() {
        let view = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let group = CGRect(x: -6010, y: -4005, width: 12_000, height: 8000)
        let tiles = CanvasGroupBackgrounds.tileFrames(ofSize: CGSize(width: 32, height: 32), in: group, shownIn: view)
        XCTAssertLessThan(tiles.count, 800)
        let covered = tiles.reduce(CGRect.null) { covered, tile in covered.union(tile) }
        XCTAssertTrue(covered.contains(view), "The view is covered: \(covered)")
        for tile in tiles {
            XCTAssertTrue(tile.intersects(view), "\(tile)")
            XCTAssertEqual((tile.minX - group.minX).truncatingRemainder(dividingBy: 32), 0, "The pattern starts at the group's corner.")
            XCTAssertEqual((tile.minY - group.minY).truncatingRemainder(dividingBy: 32), 0, "The pattern starts at the group's corner.")
        }
        let small = CGRect(x: 100, y: 100, width: 80, height: 40)
        XCTAssertEqual(CanvasGroupBackgrounds.tileFrames(ofSize: CGSize(width: 32, height: 32), in: small, shownIn: view).count, 6, "A group wholly in view has all of its own.")
        XCTAssertTrue(CanvasGroupBackgrounds.tileFrames(ofSize: CGSize(width: 32, height: 32), in: small.offsetBy(dx: 2000, dy: 0), shownIn: view).isEmpty)
    }

    func testAnUnchangedPictureIsNotDecodedAgain() async throws {
        try writePNG(width: 40, height: 30, named: "Background.png")
        let backgrounds = CanvasGroupBackgrounds()
        let nodes = [group(background: "Background.png")]
        await backgrounds.load(for: nodes, root: directory)
        let firstImage = try XCTUnwrap(backgrounds.images["Background.png"])

        await backgrounds.load(for: nodes, root: directory)

        XCTAssertTrue(try XCTUnwrap(backgrounds.images["Background.png"]) === firstImage)
    }
}
