/**
 * File: StickerPictureTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A Genmoji's or sticker's image content made the PNG a note's icon keeps and the square a folder's picture
 *              keeps: the largest size, at most 512 px, with its transparency.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
import XCTest
import ImageIO
import GraphiteTestSupport
@testable import GraphiteApple

final class StickerPictureTests: XCTestCase {
    private func alpha(of image: CGImage, x: Int, yFromTop: Int) throws -> UInt8 {
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return bytes[(yFromTop * image.width + x) * 4 + 3]
    }

    func testTheLargestSizeIsKeptWithItsTransparency() throws {
        let sticker = StickerPicture(imageContent: TestStickerContent.heic(sides: [40, 160, 96]), contentDescription: "red disc")
        let picture = try sticker.largestPicture()
        XCTAssertEqual(picture.width, 160)
        XCTAssertEqual(picture.height, 160)
        XCTAssertEqual(try alpha(of: picture, x: 1, yFromTop: 1), 0, "A sticker's corner outside its disc stays transparent")
        XCTAssertEqual(try alpha(of: picture, x: 80, yFromTop: 80), 255)
    }

    func testALargerPictureIsScaledDownToTheLongestSideKept() throws {
        let sticker = StickerPicture(imageContent: TestStickerContent.heic(sides: [800]), contentDescription: "")
        XCTAssertEqual(try sticker.largestPicture().width, StickerPicture.maximumPixels)
    }

    func testThePNGDecodesAsAPNGOfTheLargestSize() throws {
        let pngData = try StickerPicture(imageContent: TestStickerContent.heic(sides: [40, 160]), contentDescription: "").pngData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
        XCTAssertEqual(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)).width, 160)
    }

    func testAFoldersSquareCentresAWidePictureOnTransparency() throws {
        let sticker = StickerPicture(imageContent: TestStickerContent.heic(sides: [100], widthToHeight: 2), contentDescription: "")
        let square = try sticker.squarePicture()
        XCTAssertEqual(square.width, FolderIconRenderer.outputPixels)
        XCTAssertEqual(square.height, FolderIconRenderer.outputPixels)
        XCTAssertEqual(try alpha(of: square, x: 256, yFromTop: 20), 0, "Above a wide picture the square is transparent")
        XCTAssertEqual(try alpha(of: square, x: 256, yFromTop: 256), 255)
    }

    func testContentWithoutAPictureIsRefused() {
        XCTAssertThrowsError(try StickerPicture(imageContent: Data("not a picture".utf8), contentDescription: "").pngData()) { error in
            XCTAssertEqual(error as? StickerPicture.Failure, .noPicture)
        }
    }
}
