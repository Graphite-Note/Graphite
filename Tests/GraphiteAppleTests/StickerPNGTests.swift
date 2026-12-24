/**
 * File: StickerPNGTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: The PNG a sticker is kept as: see-through where nothing is drawn, turned as the page shows it, and
 *              stating the size it is placed at again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import CoreGraphics
import ImageIO
@testable import GraphiteApple

final class StickerPNGTests: XCTestCase {
    private static let bytesPerPixel = 4

    /// Red on the left half, nothing on the right.
    private func halfRedPicture(width: Int = 40, height: Int = 20) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    /// The decoded picture's size, and how opaque a pixel is, counted from its top left corner.
    private func decoded(_ pngData: Data) throws -> (size: CGSize, opacity: (_ column: Int, _ row: Int) -> UInt8) {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let bytesPerRow = picture.width * Self.bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * picture.height)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let drawnPixels = pixels
        return (CGSize(width: picture.width, height: picture.height),
                { column, row in drawnPixels[row * bytesPerRow + column * Self.bytesPerPixel + Self.bytesPerPixel - 1] })
    }

    func testWhatIsNotDrawnStaysSeeThrough() throws {
        let sticker = try decoded(try StickerPNG.data(of: try halfRedPicture(), widthInPoints: 20))
        XCTAssertEqual(sticker.size, CGSize(width: 40, height: 20))
        XCTAssertEqual(sticker.opacity(5, 10), 255)
        XCTAssertEqual(sticker.opacity(35, 10), 0)
    }

    func testAStickerIsPlacedAgainAtTheWidthItWasSavedAt() throws {
        for widthInPoints in [CGFloat(10), 20, 32] {
            let pngData = try StickerPNG.data(of: try halfRedPicture(), widthInPoints: widthInPoints)
            XCTAssertEqual(try XCTUnwrap(PictureNaturalSize.measure(ofImageData: pngData)).widthInPoints, widthInPoints, accuracy: 0.05)
        }
    }

    /// A picture enlarged on the page past one point for each of its pixels, which a resolution of 72 cannot say.
    func testAPictureShownLargerThanItsPixelsIsPlacedAgainAtThatWidth() throws {
        for (quarterTurns, widthInPoints) in [(0, CGFloat(40)), (0, 100), (1, 100)] {
            let source = try StickerPNG.data(of: try halfRedPicture(), widthInPoints: 20)
            let pngData = try StickerPNG.data(ofPicture: source, quarterTurnsClockwise: quarterTurns, widthInPoints: widthInPoints)
            XCTAssertEqual(try XCTUnwrap(PictureNaturalSize.measure(ofImageData: pngData)).widthInPoints, widthInPoints, accuracy: 0.1)
            let sticker = try decoded(pngData)
            XCTAssertEqual(sticker.size.height / sticker.size.width, quarterTurns == 0 ? 0.5 : 2, accuracy: 0.02)
            let farColumn = Int(sticker.size.width) - 3, farRow = Int(sticker.size.height) - 3
            XCTAssertEqual(sticker.opacity(2, 2), 255)
            XCTAssertEqual(sticker.opacity(farColumn, farRow), 0, "Enlarged, it is still see-through.")
        }
    }

    /// Placing keeps a picture with an alpha channel as a PNG at any price; an opaque one may become a JPEG.
    func testAnOpaquePictureStaysWithoutAnAlphaChannel() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3)),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0.5, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        let photo = try XCTUnwrap(context.makeImage())
        for (quarterTurns, widthInPoints) in [(0, CGFloat(20)), (1, 10), (0, 100)] {
            let pngData = try StickerPNG.data(of: photo, quarterTurnsClockwise: quarterTurns, widthInPoints: widthInPoints)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
            let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertTrue([CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo),
                          "\(quarterTurns) turns, \(widthInPoints) points wide")
            XCTAssertEqual(picture.colorSpace?.name, CGColorSpace.displayP3, "Its colors stay in their own space.")
        }
    }

    func testAStickerKeepsNoMorePixelsThanPlacingItWould() {
        let reduced = StickerPNG.keptPixelSize(ofPictureShownAt: (400, 200), widthInPoints: 100, maximumPixelCount: 20_000)
        XCTAssertEqual(reduced.width, 200)
        XCTAssertEqual(reduced.height, 100)
        let enlargedWithinTheBound = StickerPNG.keptPixelSize(ofPictureShownAt: (40, 20), widthInPoints: 1_000, maximumPixelCount: 20_000)
        XCTAssertEqual(enlargedWithinTheBound.width, 200)
        let kept = StickerPNG.keptPixelSize(ofPictureShownAt: (400, 200), widthInPoints: 100)
        XCTAssertEqual(kept.width, 400)
        XCTAssertEqual(kept.height, 200)
        let largest = StickerPNG.keptPixelSize(ofPictureShownAt: (9_001, 7_003), widthInPoints: 300)
        XCTAssertLessThanOrEqual(largest.width * largest.height, DrawingPictures.maximumPagePicturePixelCount)
    }

    func testAPictureIsTurnedClockwiseByQuarterTurns() throws {
        let upright = try StickerPNG.data(of: try halfRedPicture(), widthInPoints: 20)
        let turned = try decoded(try StickerPNG.data(ofPicture: upright, quarterTurnsClockwise: 1, widthInPoints: 10))
        XCTAssertEqual(turned.size, CGSize(width: 20, height: 40))
        XCTAssertEqual(turned.opacity(10, 5), 255, "The left side is on top after a turn clockwise.")
        XCTAssertEqual(turned.opacity(10, 35), 0)
        let turnedBack = try decoded(try StickerPNG.data(ofPicture: upright, quarterTurnsClockwise: -1, widthInPoints: 10))
        XCTAssertEqual(turnedBack.opacity(10, 5), 0)
        XCTAssertEqual(turnedBack.opacity(10, 35), 255)
        let halfTurned = try decoded(try StickerPNG.data(ofPicture: upright, quarterTurnsClockwise: 6, widthInPoints: 20))
        XCTAssertEqual(halfTurned.size, CGSize(width: 40, height: 20))
        XCTAssertEqual(halfTurned.opacity(5, 10), 0)
    }

    func testDataThatIsNoPictureAndAPictureWithoutAWidthAreRefused() throws {
        XCTAssertThrowsError(try StickerPNG.data(ofPicture: Data("text".utf8), quarterTurnsClockwise: 0, widthInPoints: 10)) { error in
            XCTAssertEqual(error as? StickerPNG.Failure, .unreadablePicture)
        }
        XCTAssertThrowsError(try StickerPNG.data(of: try halfRedPicture(), widthInPoints: 0)) { error in
            XCTAssertEqual(error as? StickerPNG.Failure, .cannotEncode)
        }
    }
}
