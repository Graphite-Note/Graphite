import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// What a picture chosen or taken becomes as a file in the vault: JPEG, PNG, GIF and WebP are kept as
/// they are, anything else (HEIC from the photo library, TIFF) is stored as JPEG, which Obsidian
/// and every other app can show, or as PNG when it has transparency, which a JPEG shows black.
public enum PictureFileEncoding {
    public static let convertedQuality = 0.92
    /// From here on a pixel covers what is behind it: HEIC stores its alpha channel with small errors.
    private static let lowestOpaqueAlpha: UInt8 = 250

    /// The data and file extension to save `pictureData` under; nil when it is not a picture.
    public static func fileContents(of pictureData: Data) -> (data: Data, fileExtension: String)? {
        guard let source = CGImageSourceCreateWithData(pictureData as CFData, nil), CGImageSourceGetCount(source) > 0,
              let typeIdentifier = CGImageSourceGetType(source) as String? else { return nil }
        switch typeIdentifier {
        case UTType.jpeg.identifier: return (pictureData, "jpg")
        case UTType.png.identifier: return (pictureData, "png")
        case UTType.gif.identifier: return (pictureData, "gif")
        case UTType.webP.identifier: return (pictureData, "webp")
        default:
            if let converted = pngContents(ofPictureWithTransparency: source) { return (converted, "png") }
            return jpegContents(of: source).map { converted in (converted, "jpg") }
        }
    }

    /// What a photo from the photo picker is saved as. Its bytes decide: asked for its most compatible form, the picker gives
    /// that only where it can, and a HEIC under a JPEG's name opens in no app that goes by the name. A photo Graphite cannot
    /// read keeps its bytes, under the extension of the type the picker offered.
    public static func fileContents(ofPickedPhoto photoData: Data, offeredTypes: [UTType]) -> (data: Data, fileExtension: String) {
        if let contents = fileContents(of: photoData) { return contents }
        let fileExtension = offeredTypes.first { type in type.conforms(to: .image) }?.preferredFilenameExtension ?? "jpg"
        return (photoData, fileExtension == "jpeg" ? "jpg" : fileExtension)
    }

    /// A picture with transparency as PNG (upright, at its own size); nil when nothing of it is clear, or it is no picture.
    public static func pngContents(ofPictureWithTransparency pictureData: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(pictureData as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        return pngContents(ofPictureWithTransparency: source)
    }

    /// Whether any pixel of the picture lets through what is behind it. Many apps write an alpha channel for a picture that
    /// covers everything, and a photo is several times larger as a PNG than as a JPEG.
    static func hasClearPart(_ picture: CGImage) -> Bool {
        guard ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo) else { return false }
        guard let context = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return true }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard let pixels = context.data else { return true }
        return UnsafeRawBufferPointer(start: pixels, count: context.bytesPerRow * context.height).contains { opacity in opacity < lowestOpaqueAlpha }
    }

    /// The first image of the source at its own size, turned upright: not every app reads a PNG's orientation. The alpha
    /// channel is looked for in the header first, so a photo without one is not decoded for it.
    private static func pngContents(ofPictureWithTransparency source: CGImageSource) -> Data? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], properties[kCGImagePropertyHasAlpha] as? Bool == true,
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int, let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(pixelWidth, pixelHeight),
              ] as CFDictionary), hasClearPart(picture) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, picture, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// The first image of the source as JPEG, with its orientation kept as metadata.
    private static func jpegContents(of source: CGImageSource) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, [kCGImageDestinationLossyCompressionQuality: convertedQuality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
