/**
 * File: PDFRegionPictures.swift
 * -----------------------------
 * Layer: UI
 * Description: Draws the part of a PDF's page an embedded link names, such as a highlight with the text around it, away
 *              from the main thread, and keeps the pictures drawn last.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
import PDFKit
import SwiftUI

/// The part of a page an embedded link names, drawn.
struct PDFRegionPicture: Sendable {
    let image: CGImage
    /// The part's size and its page's width as the page is shown, in points.
    let size: CGSize
    let shownPageWidth: CGFloat
    /// The text in the linked rectangle, for VoiceOver; empty on a scan.
    let text: String
}

/// Draws linked parts of pages from the files on disk. The files are only read, with a
/// document of its own for each picture, so a PDF open in a tab is not disturbed.
actor PDFRegionPictures {
    private struct FileVersion: Equatable {
        let modificationDate: Date?
        let byteCount: Int?
    }

    private final class CachedPicture {
        let fileVersion: FileVersion
        let picture: PDFRegionPicture
        init(fileVersion: FileVersion, picture: PDFRegionPicture) { self.fileVersion = fileVersion; self.picture = picture }
    }

    private static let cacheByteLimit = 24 * 1_048_576
    /// Sharp on a Retina display with the part shown up to one and a half times its size.
    private static let pixelsPerPoint: CGFloat = 3
    /// A whole page named as a rectangle is drawn a little coarser, in 16 MB at most.
    private static let largestPixelCount: CGFloat = 4_000_000

    private let cache: NSCache<NSString, CachedPicture> = {
        let cache = NSCache<NSString, CachedPicture>()
        cache.totalCostLimit = cacheByteLimit
        return cache
    }()

    /// The picture of a link's place. Nil when the file cannot be read without a password,
    /// or the page or the place is not there any more; the embed then shows the PDF's page.
    func picture(of place: PDFLinkPlace, inFileAt location: URL) -> PDFRegionPicture? {
        let key = "\(location.path)#\(place.fragment)" as NSString
        let fileVersion = Self.version(ofFileAt: location)
        if let cached = cache.object(forKey: key), cached.fileVersion == fileVersion { return cached.picture }
        guard let picture = Self.draw(place, inFileAt: location) else { return nil }
        cache.setObject(CachedPicture(fileVersion: fileVersion, picture: picture), forKey: key, cost: picture.image.bytesPerRow * picture.image.height)
        return picture
    }

    private static func version(ofFileAt location: URL) -> FileVersion {
        var location = location
        location.removeAllCachedResourceValues()
        let values = try? location.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) // Unknown: compared as unknown.
        return FileVersion(modificationDate: values?.contentModificationDate, byteCount: values?.fileSize)
    }

    private static func draw(_ place: PDFLinkPlace, inFileAt location: URL) -> PDFRegionPicture? {
        // PDFKit draws a page only while its document is there.
        guard let document = PDFDocument(url: location), !document.isLocked, let page = document.page(at: place.pageNumber - 1) else { return nil }
        return withExtendedLifetime(document) {
            let annotationRectangle = place.annotation.flatMap { annotation in PDFAnnotationObjectLookup.rectangle(of: annotation, inFileAt: location) }
            guard let region = PDFLinkedRegion(place, annotationRectangle: annotationRectangle, on: page) else { return nil }
            let shownPageWidth = page.shownSize.width
            let text = page.selection(for: region.bounds)?.string ?? ""
            // PDFKit draws the crop box: the page's content with its highlights, turned as the page is.
            page.setBounds(region.shownBounds(on: page), for: .cropBox)
            let size = page.shownSize
            guard let image = image(of: page, size: size) else { return nil }
            return PDFRegionPicture(image: image, size: size, shownPageWidth: shownPageWidth, text: text)
        }
    }

    private static func image(of page: PDFPage, size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(pixelsPerPoint, (largestPixelCount / (size.width * size.height)).squareRoot())
        let pixelWidth = max(1, Int((size.width * scale).rounded())), pixelHeight = max(1, Int((size.height * scale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.interpolationQuality = .high
        context.scaleBy(x: CGFloat(pixelWidth) / size.width, y: CGFloat(pixelHeight) / size.height)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}
