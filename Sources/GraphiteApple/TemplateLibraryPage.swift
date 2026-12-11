/**
 * File: TemplateLibraryPage.swift
 * -------------------------------
 * Layer: Apple
 * Description: The page a cover or paper of the Templates folder gives: a PDF's first page without its markup, or a
 *              picture on a page of its own shape, and that page drawn small for choosing it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import GraphiteCore

/// The page a cover or paper of the Templates folder gives. The file stays as it is in the folder; its page is made when
/// it is used, so a picture put there with Files is paper as soon as it is there.
public enum TemplateLibraryPage {
    /// The most a template's file may weigh: it is read into memory to make its page.
    public static let maximumSourceBytes = 256 * 1_048_576

    /// A one-page PDF of the template at `location`: a PDF's first page without its markup, or a picture placed on a page
    /// of its shape (`MyPaperTemplateBuilder`). Reads the file under file coordination.
    public static func pageData(ofTemplateAt location: URL) throws -> Data {
        let sourceData = try AtomicFileWriter().read(location, maximumBytes: maximumSourceBytes).data
        if isPDF(location) { return try MyPaperTemplateBuilder.templateData(fromPDF: sourceData, pageIndex: 0) }
        return try MyPaperTemplateBuilder.templateData(fromPicture: sourceData)
    }

    /// The template's page drawn small, with the size of the page it gives in PDF points; nil when it cannot be read.
    public static func preview(ofTemplateAt location: URL, longerSidePixels: Int) -> MyPaperTemplatePreview? {
        if isPDF(location) { return MyPaperTemplateNotebook.preview(ofTemplateAt: location, longerSidePixels: longerSidePixels) }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(location as CFURL, options as CFDictionary),
              let pageSize = pictureSize(of: source) else { return nil }
        let thumbnailOptions: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                 kCGImageSourceThumbnailMaxPixelSize: max(longerSidePixels, 1), kCGImageSourceShouldCacheImmediately: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else { return nil }
        return MyPaperTemplatePreview(image: image, pageSize: pageSize)
    }

    private static func isPDF(_ location: URL) -> Bool {
        location.pathExtension.lowercased() == TemplateLibraryLayout.pdfFileExtension
    }

    /// The page a picture is placed on, upright: its shape with the longer side of `MyPaperTemplateBuilder`'s pages.
    private static func pictureSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Double, let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Double,
              pixelWidth > 0, pixelHeight > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        let turnsSideways = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
        let scale = MyPaperTemplateBuilder.pictureLongerSidePoints / max(pixelWidth, pixelHeight)
        let size = CGSize(width: pixelWidth * scale, height: pixelHeight * scale)
        return turnsSideways ? CGSize(width: size.height, height: size.width) : size
    }
}
