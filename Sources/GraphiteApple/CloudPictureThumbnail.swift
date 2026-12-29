/**
 * File: CloudPictureThumbnail.swift
 * ---------------------------------
 * Layer: Apple
 * Description: The small picture a file provider keeps of a photo that is only in the cloud, shown without downloading
 *              the photo.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import CoreGraphics
import Foundation
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Finds the provider's thumbnail of a picture that is only in the cloud, as the Finder and Files show it. A gallery of
/// covers downloaded every photo in full to show each a few hundred pixels wide, eight at a time; its thumbnail is a small
/// download, the system keeps it for the next time, and the photo stays in the cloud.
struct CloudPictureThumbnail: Sendable {
    let isOnlyInTheCloud: @Sendable (URL) -> Bool
    /// The thumbnail of a file, no longer on its longer side than the pixels asked for.
    let makeThumbnail: @Sendable (URL, Int) async throws -> CGImage

    static let live = CloudPictureThumbnail(isOnlyInTheCloud: { location in FileProviderConflictVersions.isPlaceholder(location) },
                                            makeThumbnail: { location, maximumPixelDimension in
        try await systemThumbnail(of: location, maximumPixelDimension: maximumPixelDimension)
    })

    /// Nil for a file on the device, for a drawing, and where the provider has no thumbnail large enough: the caller then
    /// reads the file itself.
    func image(at location: URL, maximumPixelDimension: Int) async -> CGImage? {
        guard let thumbnail = await anyImage(at: location, maximumPixelDimension: maximumPixelDimension),
              max(thumbnail.width, thumbnail.height) * 2 >= maximumPixelDimension else { return nil }
        return thumbnail
    }

    /// The provider's thumbnail whatever its size, for a caller that shows a symbol where there is none.
    func anyImage(at location: URL, maximumPixelDimension: Int) async -> CGImage? {
        guard Self.isPhoto(location), isOnlyInTheCloud(location) else { return nil }
        return try? await makeThumbnail(location, maximumPixelDimension) // None: the caller reads the file or shows its symbol.
    }

    /// An SVG's thumbnail is drawn on white, and a PDF's lacks what Graphite draws on it.
    private static func isPhoto(_ location: URL) -> Bool {
        guard let type = UTType(filenameExtension: location.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .svg)
    }

    private static func systemThumbnail(of location: URL, maximumPixelDimension: Int) async throws -> CGImage {
        let size = CGSize(width: maximumPixelDimension, height: maximumPixelDimension)
        let request = QLThumbnailGenerator.Request(fileAt: location, size: size, scale: 1, representationTypes: .thumbnail)
        return try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
    }
}
