/**
 * File: TakenPhotoHostedTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A photo of Take Photo in the New menu is saved the way up it was taken.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(iOS)
import UIKit
import XCTest
@testable import GraphiteUI

@MainActor
final class TakenPhotoHostedTests: XCTestCase {
    /// The camera hands over the sensor's wide picture and, beside it, that it was held upright. The file held only the picture.
    func testAPhotoTakenUprightIsSavedUpright() async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let photo = UIImage(cgImage: try XCTUnwrap(context.makeImage()), scale: 1, orientation: .right)
        XCTAssertEqual(photo.size, CGSize(width: 20, height: 40))
        let encoded = await NewItemPicturePresentation.photoData(of: photo)
        let saved = try XCTUnwrap(UIImage(data: try XCTUnwrap(encoded)))
        XCTAssertEqual(saved.size, CGSize(width: 20, height: 40))
    }
}
#endif
