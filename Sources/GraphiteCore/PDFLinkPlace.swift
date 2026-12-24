/**
 * File: PDFLinkPlace.swift
 * ------------------------
 * Layer: Core
 * Description: The place on a PDF's page a link names after `#`, as Obsidian and its PDF++ plugin write it: a rectangle,
 *              an annotation or a point, read from a link and written for one.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import CoreGraphics
import Foundation

/// A place within a page of a PDF, from a link such as
/// `[[Paper.pdf#page=3&offset=72,560,0&rect=72,520,300,540]]`.
///
/// Distances are in the page's own points, from its bottom left, as PDF measures them.
/// `selection`, which counts the pieces PDF.js cuts a page's text into, cannot be found
/// with PDFKit, so a link with only that is a link to its page
/// (Docs/PDF-highlight-links-todo.md, decisions 2 and 6).
public struct PDFLinkPlace: Sendable, Equatable {
    /// An annotation as PDF.js names it, `42R`, or `42R1` with generation 1.
    public struct AnnotationObject: Sendable, Equatable {
        public let number: Int
        public let generation: Int

        public init(number: Int, generation: Int = 0) {
            self.number = number
            self.generation = generation
        }
    }

    /// One-based, as written in the link.
    public let pageNumber: Int
    /// `rect`: left, bottom, right and top.
    public let region: CGRect?
    /// `annotation`: an object of the file as it was when the link was copied.
    public let annotation: AnnotationObject?
    /// `offset`: what is shown at the view's top, without its zoom. Obsidian leaves out the
    /// left when it has none.
    public let topLeft: CGPoint?

    /// How far above a region the offset written for it is, so its first line does not
    /// touch the top of the view in Obsidian.
    private static let roomAboveRegion: CGFloat = 20
    /// Coordinates further out than this are damage, not a page: PDF pages end at 14,400
    /// points, times a user unit no reader sees in practice.
    private static let largestCoordinate = 1_000_000.0

    /// The place of a rectangle on a page, rounded outward to whole points. Nil for a
    /// rectangle with no area.
    public init?(pageNumber: Int, region: CGRect) {
        guard pageNumber >= 1, !region.isNull, !region.isInfinite, region.width > 0, region.height > 0 else { return nil }
        self.pageNumber = pageNumber
        self.region = region.integral
        annotation = nil
        topLeft = CGPoint(x: region.integral.minX, y: region.integral.maxY + Self.roomAboveRegion)
    }

    /// Reads the place from the part of a link after `#`. Nil when it names nothing more
    /// exact than a page, or no page: Obsidian and PDF++ ignore the rest without one.
    public init?(fragment: String) {
        var parameters: [String: String] = [:]
        for parameter in fragment.split(separator: "&") {
            let keyAndValue = parameter.split(separator: "=", maxSplits: 1)
            guard keyAndValue.count == 2 else { continue }
            let writtenValue = String(keyAndValue[1])
            parameters[keyAndValue[0].trimmingCharacters(in: .whitespaces).lowercased()] = writtenValue.removingPercentEncoding ?? writtenValue
        }
        guard let pageNumber = parameters["page"].flatMap({ value in Int(value.trimmingCharacters(in: .whitespaces)) }), pageNumber >= 1 else { return nil }
        let region = parameters["rect"].flatMap(Self.region(from:))
        let annotation = parameters["annotation"].flatMap(Self.annotationObject(from:))
        let topLeft = parameters["offset"].flatMap(Self.topLeft(from:))
        guard region != nil || annotation != nil || topLeft != nil else { return nil }
        self.pageNumber = pageNumber
        self.region = region
        self.annotation = annotation
        self.topLeft = topLeft
    }

    /// The links and embeds in a note that name an extent of a page, of whichever PDF, in the note's order.
    public static func links(in noteText: String) -> [(link: NoteLink, place: PDFLinkPlace)] {
        // The parts are written out in every such link: most notes have none and are not scanned.
        guard noteText.contains("page="), let links = try? NoteLinkScanner.links(in: noteText) else { return [] } // A note that cannot be read has no links.
        return links.compactMap { link in
            // A `#` in the PDF's own path comes before.
            guard let numberSign = link.target.lastIndex(of: "#"),
                  let place = PDFLinkPlace(fragment: String(link.target[link.target.index(after: numberSign)...])), place.isArea else { return nil }
            return (link, place)
        }
    }

    /// Whether the place has an extent, which an embed can show by itself.
    public var isArea: Bool { region != nil || annotation != nil }

    /// The part of a link after `#` for this place. The offset's zoom of 0 keeps the zoom
    /// Obsidian has; without a zoom Obsidian would fit the page to the width.
    public var fragment: String {
        var parameters = ["page=\(pageNumber)"]
        if let annotation {
            parameters.append("annotation=\(annotation.number)R" + (annotation.generation == 0 ? "" : "\(annotation.generation)"))
        }
        if let topLeft { parameters.append("offset=\(Self.text(topLeft.x)),\(Self.text(topLeft.y)),0") }
        if let region {
            parameters.append("rect=" + [region.minX, region.minY, region.maxX, region.maxY].map(Self.text).joined(separator: ","))
        }
        return parameters.joined(separator: "&")
    }

    private static func text(_ coordinate: CGFloat) -> String {
        coordinate == coordinate.rounded() ? String(Int(coordinate)) : String(Double(coordinate))
    }

    /// Four numbers, the corners in either order, as PDF++ takes them.
    private static func region(from value: String) -> CGRect? {
        let coordinates = value.split(separator: ",", omittingEmptySubsequences: false).map(coordinate(from:))
        guard coordinates.count == 4, let left = coordinates[0], let bottom = coordinates[1], let right = coordinates[2], let top = coordinates[3],
              left != right, bottom != top else { return nil }
        return CGRect(x: min(left, right), y: min(bottom, top), width: abs(right - left), height: abs(top - bottom))
    }

    private static func topLeft(from value: String) -> CGPoint? {
        let coordinates = value.split(separator: ",", omittingEmptySubsequences: false).map(coordinate(from:))
        guard coordinates.count >= 2, let top = coordinates[1] else { return nil }
        return CGPoint(x: coordinates[0] ?? 0, y: top)
    }

    private static func coordinate(from text: some StringProtocol) -> Double? {
        guard let coordinate = Double(text.trimmingCharacters(in: .whitespaces)), coordinate.isFinite, abs(coordinate) <= largestCoordinate else { return nil }
        return coordinate
    }

    private static func annotationObject(from value: String) -> AnnotationObject? {
        let parts = value.trimmingCharacters(in: .whitespaces).split(separator: "R", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let number = Int(parts[0]), number > 0 else { return nil }
        if parts[1].isEmpty { return AnnotationObject(number: number) }
        return Int(parts[1]).flatMap { generation in generation >= 0 ? AnnotationObject(number: number, generation: generation) : nil }
    }
}
