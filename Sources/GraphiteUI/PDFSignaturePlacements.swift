/**
 * File: PDFSignaturePlacements.swift
 * ----------------------------------
 * Layer: UI
 * Description: Which strokes of a page's ink are signatures, told from handwriting by the one date a signature's strokes
 *              share.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
import PencilKit

extension PDFSignatureInk {
    /// The dates of the signatures in a page's drawing, in the order of their first strokes.
    ///
    /// A signature is two strokes or more of one date: strokes written by hand have each their own, and the pieces the pixel
    /// eraser leaves of one, or its copies, have its shape. An imported notebook's page of handwriting had one date until
    /// December 2026 and is none.
    /// - Parameter knownDates: Dates known to be signatures', which one of a single stroke is told by.
    static func placementDates(in drawing: PKDrawing, knownDates: [Date]) -> [Date] {
        let strokes = drawing.strokes
        let byDate = strokes.indices.sorted { first, second in
            (strokes[first].path.creationDate, first) < (strokes[second].path.creationDate, second)
        }
        var firstPositions: [(position: Int, date: Date)] = []
        var start = byDate.startIndex
        while start < byDate.endIndex {
            let date = strokes[byDate[start]].path.creationDate
            let end = byDate[start...].firstIndex { position in !isSameDate(strokes[position].path.creationDate, date) } ?? byDate.endIndex
            let group = byDate[start..<end].map { position in strokes[position] }
            if knownDates.contains(where: { known in isSameDate(known, date) }) || (haveSeveralShapes(group) && !ImportedInkRecognition.areImported(group)) {
                firstPositions.append((byDate[start..<end].min() ?? byDate[start], date))
            }
            start = end
        }
        return firstPositions.sorted { first, second in first.position < second.position }.map(\.date)
    }

    /// A frame of a page's drawing space in the page's own coordinates.
    static func pageRectangle(of frame: CGRect, in coordinates: PageCoordinates) -> CGRect {
        let corner = coordinates.pdfPoint(fromOverlay: CGPoint(x: frame.minX, y: frame.minY))
        let oppositeCorner = coordinates.pdfPoint(fromOverlay: CGPoint(x: frame.maxX, y: frame.maxY))
        return CGRect(x: min(corner.x, oppositeCorner.x), y: min(corner.y, oppositeCorner.y),
                      width: abs(oppositeCorner.x - corner.x), height: abs(oppositeCorner.y - corner.y))
    }

    /// How far the ends of two strokes of one shape may differ: a drawing written and read back rounds its points.
    private static let sameShapeTolerancePoints: CGFloat = 0.5

    private static func haveSeveralShapes(_ strokes: [PKStroke]) -> Bool {
        guard strokes.count > 1, let first = strokes.first else { return false }
        return strokes.dropFirst().contains { stroke in !isSameShape(stroke.path, first.path) }
    }

    private static func isSameShape(_ path: PKStrokePath, _ other: PKStrokePath) -> Bool {
        guard path.count == other.count else { return false }
        guard let start = path.first?.location, let end = path.last?.location,
              let otherStart = other.first?.location, let otherEnd = other.last?.location else { return true }
        return abs((end.x - start.x) - (otherEnd.x - otherStart.x)) < sameShapeTolerancePoints
            && abs((end.y - start.y) - (otherEnd.y - otherStart.y)) < sameShapeTolerancePoints
    }
}
