import CoreGraphics
import Foundation

/// Which export pages an element of a note's continuous document is on, and how many pages the note fills. An element
/// is on every page its vertical extent touches, from the page of its lowest y to the page of its highest y, so a
/// stroke that crosses a page is drawn there; positions are assigned to pages as the reference reader assigns them
/// (`NotabilityPageGeometry.pagePosition`). One extent rule serves the page count and the pages' contents.
struct NotabilityPagePlacement {
    let geometry: NotabilityPageGeometry

    func isOnPage(_ pageNumber: Int, lowestY: Double, highestY: Double) -> Bool {
        guard let firstPage = geometry.pagePosition(ofVerticalPosition: lowestY),
              let lastPage = geometry.pagePosition(ofVerticalPosition: highestY) else { return false }
        return firstPage <= Double(pageNumber) && Double(pageNumber) <= lastPage
    }

    /// The curves on the page, in drawing order. Only curves whose lowest y is within a page and the tallest curve's
    /// extent above the page are looked at, and the scan stops at the first curve that starts below the page.
    func curveIndices(onPage pageNumber: Int, of ink: NotabilityInk) -> [Int] {
        guard let pageHeight = geometry.pageHeightInUnits else { return [] }
        let page = Double(pageNumber)
        // One page of slack covers the rounding of the floor division that assigns a position to a page.
        let earliestLowestY = (page - 2) * pageHeight - ink.tallestVerticalExtent
        var onPage: [Int] = []
        for extent in ink.curveExtents(fromLowestY: earliestLowestY) {
            guard let firstPage = geometry.pagePosition(ofVerticalPosition: extent.lowestY), firstPage <= page else { break }
            if isOnPage(pageNumber, lowestY: extent.lowestY, highestY: extent.highestY) { onPage.append(extent.curveIndex) }
        }
        return onPage.sorted()
    }

    /// The number of pages content reaches: the page of the bottom of the ink, of the shapes and of the pictures' turned
    /// frames, or the last page made from an imported PDF when that is later (a lecture is seldom written on to its last
    /// page), at least 1; nil when the page height is not known. What a damaged note places beyond `greatestPageNumber`
    /// counts for nothing, so one stray point neither makes millions of pages nor leaves the note without any.
    func pageCount(ink: NotabilityInk, note: NotabilityNote) -> Int? {
        guard let bottomOfLastPage else { return nil }
        return pageCount(inkBottomY: ink.highestY(above: bottomOfLastPage), note: note)
    }

    /// `inkBottomY` is on a page up to `greatestPageNumber`; nil for a note without ink.
    func pageCount(inkBottomY: Double?, note: NotabilityNote) -> Int? {
        guard let bottomOfLastPage else { return nil }
        let pictureBottoms = note.pictures.compactMap { picture in
            let extent = Self.verticalExtent(of: picture)
            return Self.bottom(ofLowest: extent.lowest, highest: extent.highest, above: bottomOfLastPage)
        }
        let bottomOfContent = ((inkBottomY.map { bottomY in [bottomY] } ?? []) + pictureBottoms + [0]).max() ?? 0
        let shapePages = note.shapes.compactMap { shape in pageNumber(ofVerticalPosition: Self.verticalExtent(of: shape).highest) }
        let importedPages = note.importedPDFPages.compactMap { page in page.pdfFile == nil ? nil : page.documentPageNumber }
        let lastOtherPage = (shapePages + importedPages).filter { page in page <= Self.greatestPageNumber }.max() ?? 1
        return pageNumber(ofVerticalPosition: bottomOfContent).map { lastWrittenPage in max(lastWrittenPage, lastOtherPage) }
    }

    /// More pages than any note has.
    static let greatestPageNumber = 10_000

    /// Where the page `greatestPageNumber` ends; nil when the page height is not known.
    private var bottomOfLastPage: Double? {
        geometry.pageHeightInUnits.map { pageHeight in pageHeight * Double(Self.greatestPageNumber) }
    }

    /// Whether an element goes on beyond any page a note has, below them or as far above, or has no position that is a
    /// number: only a damaged note's does. False when the page height is not known, since no page is made then.
    func reachesBeyondPages(_ extent: (lowest: Double, highest: Double)) -> Bool {
        guard let bottomOfLastPage else { return false }
        return !(extent.lowest > -bottomOfLastPage && extent.lowest <= extent.highest && extent.highest < bottomOfLastPage)
    }

    /// Whether all of an element is beyond any page a note has.
    func isBeyondPages(_ extent: (lowest: Double, highest: Double)) -> Bool {
        guard let bottomOfLastPage else { return false }
        return !(extent.highest > -bottomOfLastPage && extent.lowest < bottomOfLastPage)
    }

    /// The bottom of an element's extent; its top when only that is above `limit`, and nil when it is all beyond.
    static func bottom(ofLowest lowestY: Double, highest highestY: Double, above limit: Double) -> Double? {
        if highestY < limit { return highestY }
        return lowestY < limit ? lowestY : nil
    }

    private func pageNumber(ofVerticalPosition verticalPosition: Double) -> Int? {
        geometry.pagePosition(ofVerticalPosition: verticalPosition).flatMap(NotabilityPageGeometry.pageNumber(fromPagePosition:))
    }

    /// From the top to the bottom of the picture as turned about its center.
    static func verticalExtent(of picture: NotabilityPicture) -> (lowest: Double, highest: Double) {
        let center = Double(picture.origin.y + picture.size.height / 2)
        let halfHeight = abs(Double(picture.size.width) / 2 * sin(picture.rotationRadiansClockwise))
            + abs(Double(picture.size.height) / 2 * cos(picture.rotationRadiansClockwise))
        return (center - halfHeight, center + halfHeight)
    }

    /// From the lowest to the highest of a curve's points whose position is a number; +∞ and −∞ when it has none.
    static func verticalExtent(of curve: NotabilityCurve) -> (lowest: Double, highest: Double) {
        curve.points.reduce((Double.infinity, -Double.infinity)) { extent, point in
            point.y.isFinite ? (min(extent.0, Double(point.y)), max(extent.1, Double(point.y))) : extent
        }
    }

    /// From the lowest to the highest of a shape's start, end and control point.
    static func verticalExtent(of shape: NotabilityShape) -> (lowest: Double, highest: Double) {
        let positions = [shape.start.y, shape.end.y] + (shape.quadraticControlPoint.map { point in [point.y] } ?? [])
        return (Double(positions.min() ?? 0), Double(positions.max() ?? 0))
    }
}
