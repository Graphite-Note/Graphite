/**
 * File: TestStickerContent.swift
 * ------------------------------
 * Layer: Tests
 * Description: The image content of a Genmoji made for tests: a HEIC with a transparent red disc at several sizes, its
 *              identifier and its words in the TIFF fields NSAdaptiveImageGlyph reads them from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum TestStickerContent {
    /// A HEIC holding a red disc on transparency at each side of `sides`, `width` times as wide as tall when not 1.
    /// `NSAdaptiveImageGlyph(imageContent:)` accepts it only with the identifier in DocumentName (the system's own
    /// format is not documented); the words go in ImageDescription, as the glyph's `contentDescription`.
    public static func heic(sides: [Int], identifier: String = "test-sticker", description: String = "red disc",
                            widthToHeight: CGFloat = 1) -> Data {
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, UTType.heic.identifier as CFString, sides.count, nil) else { return Data() }
        let properties: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDocumentName: identifier,
                                                                           kCGImagePropertyTIFFImageDescription: description]]
        for side in sides {
            guard let picture = disc(height: side, width: Int(CGFloat(side) * widthToHeight)) else { return Data() }
            CGImageDestinationAddImage(destination, picture, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { return Data() }
        return encoded as Data
    }

    private static func disc(height: Int, width: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fillEllipse(in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
