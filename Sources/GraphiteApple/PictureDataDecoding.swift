/**
 * File: PictureDataDecoding.swift
 * -------------------------------
 * Layer: Apple
 * Description: Pixels from a picture's bytes read off the web, an SVG included, which ImageIO cannot read: for icons of
 *              notes written as web addresses, such as Notion's own icon set.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import CoreGraphics
import ImageIO

/// A picture whose bytes no decoder reads.
public enum PictureDataDecodingError: Error, Equatable {
    case unreadable
}

/// Decodes a picture held in memory, no larger than `maximumPixelDimension` on its longest side.
public enum PictureDataDecoding {
    public static func image(from pictureData: Data, maximumPixelDimension: Int) throws -> CGImage {
        let limit = PreviewPixelLimit(maximumPixelDimension: maximumPixelDimension)
        if isSVG(pictureData) { return try SVGImageRenderer.image(fromFileData: pictureData, limit: limit) }
        guard let source = CGImageSourceCreateWithData(pictureData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: limit.maximumPixelDimension,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { throw PictureDataDecodingError.unreadable }
        return image
    }

    /// Whether the bytes are SVG markup: their first element is an `<svg>`, after any XML declaration, document type or
    /// comment. Adobe Illustrator writes more than a thousand bytes of those before it.
    static func isSVG(_ pictureData: Data) -> Bool {
        let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        let text = pictureData.starts(with: byteOrderMark) ? pictureData.dropFirst(byteOrderMark.count) : pictureData
        guard let firstByte = text.first(where: { byte in !isSpace(byte) }), firstByte == UInt8(ascii: "<") else { return false }
        var remaining = text
        while let tagStart = remaining.firstIndex(of: UInt8(ascii: "<")) {
            remaining = remaining[(tagStart + 1)...]
            if remaining.starts(with: "!--".utf8) {
                guard let commentEnd = remaining.range(of: Data("-->".utf8)) else { return false }
                remaining = remaining[commentEnd.upperBound...]
            } else if let mark = remaining.first, mark != UInt8(ascii: "!"), mark != UInt8(ascii: "?") {
                return String(decoding: remaining.prefix(3), as: UTF8.self).lowercased() == "svg"
            }
        }
        return false
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
}
