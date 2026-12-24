/**
 * File: StickerPNG.swift
 * ----------------------
 * Layer: Apple
 * Description: The PNG a sticker is kept as: a picture's pixels, turned as its page shows them and see-through where
 *              the picture is, with the size it is placed at again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Makes the PNG a sticker is kept as. The file states a resolution, as a scan does, so the sticker is placed again at
/// the size it was saved at (`PictureNaturalSize`), whatever its pixels.
public enum StickerPNG {
    /// Why no PNG was made.
    public enum Failure: LocalizedError, Equatable {
        case unreadablePicture
        case cannotEncode

        public var errorDescription: String? {
            switch self {
            case .unreadablePicture: "This picture could not be read, so no sticker was saved."
            case .cannotEncode: "This picture could not be written as a PNG, so no sticker was saved."
            }
        }
    }

    private static let pointsPerInch = 72.0
    /// The least resolution stated. `PictureNaturalSize` takes 72 dots per inch and fewer for no resolution at all, and a
    /// PNG keeps it in whole pixels per metre, which rounds it.
    private static let leastDotsPerInch = 73.0

    /// The PNG of an encoded picture, turned clockwise by quarter turns, shown `widthInPoints` wide once turned.
    public static func data(ofPicture imageData: Data, quarterTurnsClockwise: Int, widthInPoints: CGFloat) throws -> Data {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadablePicture }
        return try data(of: picture, quarterTurnsClockwise: quarterTurnsClockwise, widthInPoints: widthInPoints)
    }

    /// The PNG of a picture, turned clockwise by quarter turns, shown `widthInPoints` wide once turned. It keeps the
    /// picture's pixels, but for a picture shown larger than its pixels state, which is enlarged, and one with more
    /// pixels than a page's picture keeps, which is reduced to those.
    public static func data(of picture: CGImage, quarterTurnsClockwise: Int = 0, widthInPoints: CGFloat) throws -> Data {
        guard widthInPoints > 0 else { throw Failure.cannotEncode }
        let turns = ((quarterTurnsClockwise % 4) + 4) % 4
        let isSideways = turns % 2 == 1
        let shownSize = (width: isSideways ? picture.height : picture.width, height: isSideways ? picture.width : picture.height)
        let keptSize = keptPixelSize(ofPictureShownAt: shownSize, widthInPoints: Double(widthInPoints))
        let keptPicture = turns == 0 && keptSize == shownSize ? picture
            : try redrawn(picture, quarterTurnsClockwise: turns, width: keptSize.width, height: keptSize.height)
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { throw Failure.cannotEncode }
        let dotsPerInch = Double(keptPicture.width) * pointsPerInch / Double(widthInPoints)
        CGImageDestinationAddImage(destination, keptPicture, [kCGImagePropertyDPIWidth: dotsPerInch, kCGImagePropertyDPIHeight: dotsPerInch] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotEncode }
        return output as Data
    }

    /// The pixels kept: enough for a resolution that is taken for one, and no more than placing the sticker would keep.
    static func keptPixelSize(ofPictureShownAt shownSize: (width: Int, height: Int), widthInPoints: Double,
                              maximumPixelCount: Int = DrawingPictures.maximumPagePicturePixelCount) -> (width: Int, height: Int) {
        let width = Double(shownSize.width), height = Double(shownSize.height)
        let enlargement = max(1, (widthInPoints * leastDotsPerInch / pointsPerInch).rounded(.up) / width)
        let bound = (Double(maximumPixelCount) / (width * height)).squareRoot()
        if bound < enlargement { return (max(1, Int(width * bound)), max(1, Int(height * bound))) } // Rounded down, within the bound.
        return (Int((width * enlargement).rounded()), Int((height * enlargement).rounded()))
    }

    /// The picture drawn turned into `width` by `height` pixels. An opaque picture stays without an alpha channel, so
    /// placing it may keep it as a JPEG as it would the picture itself.
    private static func redrawn(_ picture: CGImage, quarterTurnsClockwise turns: Int, width: Int, height: Int) throws -> CGImage {
        let isOpaque = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
        let ownColorSpace = picture.colorSpace.flatMap { space in space.model == .rgb && space.supportsOutput ? space : nil }
        guard let colorSpace = ownColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: (isOpaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue) else { throw Failure.cannotEncode }
        context.interpolationQuality = .high
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2) // The context counts upward, where a clockwise turn is negative.
        let upright = turns % 2 == 1 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        context.draw(picture, in: CGRect(x: -upright.width / 2, y: -upright.height / 2, width: upright.width, height: upright.height))
        guard let redrawnPicture = context.makeImage() else { throw Failure.cannotEncode }
        return redrawnPicture
    }
}
