import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import GraphiteApple

final class PictureFileEncodingTests: XCTestCase {
    private func picture(type: UTType, alphaInfo: CGImageAlphaInfo = .noneSkipLast, clearsRightHalf: Bool = false) throws -> Data {
        var pixels = [UInt8](repeating: clearsRightHalf ? 200 : 255, count: 40 * 20 * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 160,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: alphaInfo.rawValue))
        if clearsRightHalf { context.clear(CGRect(x: 20, y: 0, width: 20, height: 20)) }
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    func testJPEGPNGAndGIFAreKeptByteForByte() throws {
        for (type, fileExtension) in [(UTType.jpeg, "jpg"), (UTType.png, "png"), (UTType.gif, "gif")] {
            let original = try picture(type: type)
            let contents = try XCTUnwrap(PictureFileEncoding.fileContents(of: original), fileExtension)
            XCTAssertEqual(contents.data, original, fileExtension)
            XCTAssertEqual(contents.fileExtension, fileExtension)
        }
    }

    func testAPictureOfAnotherTypeIsStoredAsJPEG() throws {
        let contents = try XCTUnwrap(PictureFileEncoding.fileContents(of: try picture(type: .tiff)))
        XCTAssertEqual(contents.fileExtension, "jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(contents.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
    }

    /// The photo picker's HEIC was saved as it was under the name of a JPEG.
    func testAPickedPhotoIsSavedAsWhatItsBytesAre() throws {
        for offeredTypes in [[UTType.heic], [.jpeg, .heic], []] {
            let contents = PictureFileEncoding.fileContents(ofPickedPhoto: try picture(type: .heic), offeredTypes: offeredTypes)
            XCTAssertEqual(contents.fileExtension, "jpg")
            let source = try XCTUnwrap(CGImageSourceCreateWithData(contents.data as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
        }
        let original = try picture(type: .png)
        let kept = PictureFileEncoding.fileContents(ofPickedPhoto: original, offeredTypes: [.heic])
        XCTAssertEqual(kept.data, original)
        XCTAssertEqual(kept.fileExtension, "png", "What came, not what was offered.")
        let unreadable = Data("text".utf8)
        let keptUnreadable = PictureFileEncoding.fileContents(ofPickedPhoto: unreadable, offeredTypes: [.heic])
        XCTAssertEqual(keptUnreadable.data, unreadable, "Nothing is lost.")
        XCTAssertEqual(keptUnreadable.fileExtension, "heic")
        XCTAssertEqual(PictureFileEncoding.fileContents(ofPickedPhoto: unreadable, offeredTypes: [.jpeg]).fileExtension, "jpg")
    }

    func testAWebPPictureIsKeptAsItIs() throws {
        // One white pixel: the system reads WebP but writes none.
        let original = try XCTUnwrap(Data(base64Encoded: "UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAgA0JaQAA3AA/vuUAAA="))
        let contents = try XCTUnwrap(PictureFileEncoding.fileContents(of: original))
        XCTAssertEqual(contents.data, original)
        XCTAssertEqual(contents.fileExtension, "webp")
    }

    func testSomethingThatIsNotAPictureIsRefused() {
        XCTAssertNil(PictureFileEncoding.fileContents(of: Data("text".utf8)))
    }

    /// A cut-out from the photo library: as a JPEG its clear part was black.
    func testAPictureWithTransparencyKeepsItAsPNG() throws {
        for type in [UTType.heic, .tiff] {
            let contents = try XCTUnwrap(PictureFileEncoding.fileContents(of: try picture(type: type, alphaInfo: .premultipliedLast, clearsRightHalf: true)), type.identifier)
            XCTAssertEqual(contents.fileExtension, "png", type.identifier)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(contents.data as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.png.identifier)
            let saved = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual([saved.width, saved.height], [40, 20], type.identifier)
            XCTAssertEqual(try alpha(of: saved, column: 30), 0, type.identifier)
            XCTAssertGreaterThan(try alpha(of: saved, column: 10), 190, type.identifier)
        }
    }

    /// Many apps write an alpha channel for a picture that covers everything: as a PNG, a photo would be several times larger.
    func testAnAlphaChannelWithoutAClearPartStaysJPEG() throws {
        let original = try picture(type: .tiff, alphaInfo: .premultipliedLast)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(original as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyHasAlpha] as? Bool, true)
        XCTAssertEqual(PictureFileEncoding.fileContents(of: original)?.fileExtension, "jpg")
        XCTAssertNil(PictureFileEncoding.pngContents(ofPictureWithTransparency: original))
    }

    /// How opaque a pixel of the middle row is, from 0 to 255.
    private func alpha(of picture: CGImage, column: Int) throws -> UInt8 {
        let context = try XCTUnwrap(CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return pixels[(picture.height / 2 * picture.width + column) * 4 + 3]
    }
}
