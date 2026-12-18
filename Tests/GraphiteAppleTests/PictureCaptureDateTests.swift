/**
 * File: PictureCaptureDateTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Whether a picture's bytes record when it was taken: the dates the photo library reads itself, and pictures
 *              that record none.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import GraphiteApple

/// A picture records its date in Exif's original or digitized time or in TIFF's date. One without them, as a drawing,
/// and bytes that are no picture record none.
final class PictureCaptureDateTests: XCTestCase {
    /// A small picture of `type` written by ImageIO with `properties` as its metadata.
    static func picture(_ type: UTType, properties: [CFString: Any]) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let pictureData = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(pictureData, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return pictureData as Data
    }

    func testEachDateThePhotoLibraryReadsCounts() throws {
        let exifOriginal: [CFString: Any] = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2019:05:04 13:14:15"]]
        let exifDigitized: [CFString: Any] = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeDigitized: "2017:03:03 10:00:00"]]
        let tiffDate: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: "2016:06:06 10:00:00"]]

        XCTAssertTrue(PictureCaptureDate.isRecorded(in: try Self.picture(.jpeg, properties: exifOriginal)))
        XCTAssertTrue(PictureCaptureDate.isRecorded(in: try Self.picture(.jpeg, properties: exifDigitized)))
        XCTAssertTrue(PictureCaptureDate.isRecorded(in: try Self.picture(.jpeg, properties: tiffDate)))
        XCTAssertTrue(PictureCaptureDate.isRecorded(in: try Self.picture(.png, properties: exifOriginal)), "A PNG can record Exif too.")
    }

    func testAPictureWithoutADateAndBytesThatAreNoPictureRecordNone() throws {
        XCTAssertFalse(PictureCaptureDate.isRecorded(in: try Self.picture(.png, properties: [:])))
        XCTAssertFalse(PictureCaptureDate.isRecorded(in: try Self.picture(.jpeg, properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "No date here"]])))
        XCTAssertFalse(PictureCaptureDate.isRecorded(in: Data([0x89, 0x50, 0x4E, 0x47, 0x0A])), "Cut-off bytes record no date.")
        XCTAssertFalse(PictureCaptureDate.isRecorded(in: Data()))
    }
}
