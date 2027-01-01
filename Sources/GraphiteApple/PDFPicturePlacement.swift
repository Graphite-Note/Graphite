/**
 * File: PDFPicturePlacement.swift
 * -------------------------------
 * Layer: Apple
 * Description: Where a picture placed on a PDF page is, read without the picture itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore

/// Where a picture Graphite placed on a page is and what it is called, without its bytes. Scrolling with a picture
/// selected and every touch and Pencil stroke on a page ask this of each picture on it, and a photo's bytes are megabytes
/// of text to decode (`PDFPicture.init(annotation:)`).
public struct PDFPicturePlacement: Sendable, Equatable {
    /// The annotation's name, unique in its document.
    public let name: String
    /// Where the picture is before it is turned by hand (`PDFPicture.bounds`).
    public let bounds: CGRect
    /// How many quarter turns clockwise the page was shown at when the picture was placed.
    public let quarterTurns: Int
    /// How far it is turned by hand, clockwise as the page is shown (`PDFPicture.rotationRadians`).
    public let rotationRadians: Double
    /// For the picture of a note's section: the section's address (`PDFPicture.sectionLinkAddress`).
    public let sectionLinkAddress: String?
    /// For the picture of a note's section: a digest of the text it was drawn from.
    public let sectionTextDigest: String?
    /// How long the stored text of the picture is, which changes with nearly every other picture put in its place.
    public let storedImageLength: Int

    /// The placement of the picture a Graphite stamp annotation holds, or nil for any other annotation, and for one whose
    /// stored picture is not written as Graphite writes it or is too large. Whether the picture itself can be read is not known.
    public init?(annotation: PDFAnnotation) {
        guard let storedImage = PDFPicture.storedImage(in: annotation), let name = annotation.persistentName else { return nil }
        let turn = PDFPicture.storedTurn(of: annotation)
        self.name = name
        bounds = turn?.bounds ?? annotation.bounds
        let storedTurns = (annotation.value(forAnnotationKey: PDFPageManager.pictureTurnsKey) as? NSNumber)?.intValue ?? 0
        quarterTurns = ((storedTurns % 4) + 4) % 4
        rotationRadians = PictureRotation.normalized(turn?.rotationRadians ?? 0)
        sectionLinkAddress = PDFPageManager.sectionLinkAddress(of: annotation)
        sectionTextDigest = annotation.value(forAnnotationKey: PDFPageManager.sectionTextDigestKey) as? String
        storedImageLength = storedImage.length
    }

    /// The annotation's rectangle: the upright box around the picture as turned (`PDFPicture.annotationBounds`).
    public var annotationBounds: CGRect { PictureRotation.boundingRectangle(of: bounds, turnedBy: -rotationRadians) }

    /// Whether the picture, as turned, covers a point of the page.
    public func contains(_ pagePoint: CGPoint) -> Bool {
        // Page coordinates count upward, where a clockwise turn is a negative angle.
        PictureRotation.rectangle(bounds, turnedBy: -rotationRadians, contains: pagePoint)
    }
}

extension PDFPageManager {
    /// Where the pictures Graphite placed on a page are, the lowest first, without reading the pictures.
    public static func picturePlacements(on page: PDFPage) -> [PDFPicturePlacement] {
        page.annotations.compactMap(PDFPicturePlacement.init(annotation:))
    }

    /// The picture with this name on the page, the only one that is decoded.
    public static func picture(named name: String, on page: PDFPage) -> PDFPicture? {
        page.annotations.lazy.filter { annotation in annotation.persistentName == name }.compactMap(PDFPicture.init(annotation:)).first
    }
}
