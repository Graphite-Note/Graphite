/**
 * File: StickerPicture.swift
 * --------------------------
 * Layer: Apple
 * Description: A Genmoji, sticker or Memoji as the emoji keyboard or the Character Viewer inserts it (an adaptive image
 *              glyph's image content, a HEIC holding several sizes), made the PNG a note's or a folder's icon keeps.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import CoreGraphics
import ImageIO

/// A Genmoji, sticker or Memoji chosen as an icon: the glyph's image content and the words that describe it.
public struct StickerPicture: Equatable, Sendable {
    /// The glyph's image content as the system wrote it: a HEIC with the same square picture at several sizes.
    public let imageContent: Data
    /// What the glyph shows ("cat wearing a party hat"), as VoiceOver reads it; empty when it has no words.
    public let contentDescription: String

    /// The longest side kept: the largest size a Genmoji holds, and the side of a folder's picture.
    public static let maximumPixels = 512

    public init(imageContent: Data, contentDescription: String) {
        self.imageContent = imageContent
        self.contentDescription = contentDescription
    }

    /// Why a sticker gave no picture.
    public enum Failure: LocalizedError, Equatable {
        /// The image content holds no picture ImageIO decodes.
        case noPicture

        public var errorDescription: String? {
            "The Genmoji or sticker holds no picture Graphite can read, so it was not made the icon."
        }
    }

    /// The largest of the sizes the content holds, scaled down to `maximumPixels` when larger, with its transparency.
    public func largestPicture(maximumPixels: Int = Self.maximumPixels) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(imageContent as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw Failure.noPicture
        }
        let pictureCount = CGImageSourceGetCount(source)
        guard pictureCount > 0 else { throw Failure.noPicture }
        let largestIndex = (0..<pictureCount).max { first, second in
            Self.pixelArea(at: first, in: source) < Self.pixelArea(at: second, in: source)
        } ?? 0
        // A thumbnail of a HEIC is made from its primary picture whatever index is asked for, so the size is decoded
        // itself and scaled here.
        guard let picture = CGImageSourceCreateImageAtIndex(source, largestIndex, nil) else { throw Failure.noPicture }
        let longestSide = max(picture.width, picture.height)
        guard longestSide > maximumPixels else { return picture }
        let scale = CGFloat(maximumPixels) / CGFloat(longestSide)
        return try Self.drawn(picture, width: max(1, Int((CGFloat(picture.width) * scale).rounded())),
                              height: max(1, Int((CGFloat(picture.height) * scale).rounded())), in: nil)
    }

    /// The largest size as PNG, the file a note's icon keeps in the vault.
    public func pngData() throws -> Data {
        try FolderIconRenderer.pngData(of: try largestPicture())
    }

    /// The picture centred on a transparent square `pixels` wide, as a folder's picture drawn on the folder is kept.
    public func squarePicture(pixels: Int = FolderIconRenderer.outputPixels) throws -> CGImage {
        let picture = try largestPicture(maximumPixels: pixels)
        let side = CGFloat(pixels)
        let scale = min(side / CGFloat(picture.width), side / CGFloat(picture.height))
        let drawnSize = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
        return try Self.drawn(picture, width: pixels, height: pixels,
                              in: CGRect(x: (side - drawnSize.width) / 2, y: (side - drawnSize.height) / 2,
                                         width: drawnSize.width, height: drawnSize.height))
    }

    /// `picture` drawn on transparency `width` by `height` pixels, into `frame`, or over the whole when nil.
    private static func drawn(_ picture: CGImage, width: Int, height: Int, in frame: CGRect?) throws -> CGImage {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.noPicture }
        context.interpolationQuality = .high
        context.draw(picture, in: frame ?? CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw Failure.noPicture }
        return image
    }

    private static func pixelArea(at index: Int, in source: CGImageSource) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return 0 }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return width * height
    }
}
