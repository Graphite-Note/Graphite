/**
 * File: PDFInkPlacement.swift
 * ---------------------------
 * Layer: Apple
 * Description: Finds that another app cropped a PDF page, showed it whole again or moved some of its ink after Graphite
 *              wrote it, and moves the strokes of the drawing kept for editing that ink to where the ink is.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import GraphiteCore

/// Where a page's ink is: the place of each stroke's annotation, and the page's boxes.
///
/// The drawing kept for editing a page's ink counts from the top-left corner of the page as it was shown when it was
/// written, while the ink's annotations are placed on the page itself. Another app that changes what is shown of the page
/// (Preview's Crop, once or again, or taken away) moves that corner and leaves the annotations, and one that moves a stroke
/// leaves the drawing, so the drawing would show the ink beside where it is, and a stroke written next would be saved there.
///
/// Each stroke is placed by its own annotation: versions of Graphite that did not place the ink went on writing on such
/// pages, so one drawing can hold strokes from before a crop, which have to move, and from after it, which are right.
struct PDFInkPlacement: Sendable, Equatable {
    /// The bounds of the strokes' annotations, in the page's space, by stroke name. Of a group the shown page holds
    /// combined, those of its first stroke and of the strokes written since; the others' are in its file.
    let strokeBounds: [String: CGRect]
    let combinedInkGroup: PDFCombinedInkGroup?
    let cropBox: CGRect
    let mediaBox: CGRect

    /// Two places this close are the same: older versions of Graphite wrote a stroke's width, and so its bounds, a little
    /// otherwise.
    private static let tolerance: CGFloat = 1
    /// How far a stroke's points or its own bounds, known without converting it, may be from its ink before it is converted
    /// to tell. The bounds are within a point of it for ink up to four points wide (measured on macOS 27.2, every ink).
    private static let toleranceBeforeConverting: CGFloat = 2
    /// Two rectangles whose sides differ by less are the same ink: what one version writes reads back within a hundredth.
    private static let sameInkTolerance: CGFloat = 0.25
    /// How many strokes, spread over the drawing, are converted on every page: a move of the whole page too short to tell
    /// from the strokes' bounds is found by them.
    private static let convertedSampleCount = 8

    static func == (leftPlacement: Self, rightPlacement: Self) -> Bool {
        leftPlacement.strokeBounds == rightPlacement.strokeBounds && leftPlacement.combinedInkGroup === rightPlacement.combinedInkGroup
            && leftPlacement.cropBox == rightPlacement.cropBox && leftPlacement.mediaBox == rightPlacement.mediaBox
    }

    /// The drawing with each stroke whose ink is elsewhere on the page moved there; the drawing as it is when all are in
    /// place, as they are unless another app changed the page.
    func placed(_ drawing: PKDrawing, strokeNames: [String]) -> PKDrawing {
        let strokes = drawing.strokes
        guard strokeNames.count == strokes.count,
              let page = try? PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size) else { return drawing } // A page without a size.
        let allStrokeBounds = strokeBounds.merging(combinedInkGroup?.strokeBoundsInFile() ?? [:]) { bounds, _ in bounds }
        let annotationBounds = strokeNames.map { name in allStrokeBounds[name] }
        guard mayHoldMovedInk(strokes, annotationBounds: annotationBounds, on: page) else { return drawing }

        // One stroke at least was moved: all are converted, so none that seemed to be in place is left behind by a short move.
        let distances = zip(strokes, annotationBounds).map { stroke, bounds in
            bounds.flatMap { bounds in distance(of: stroke, to: bounds, on: page) }
        }
        // Strokes moved together are moved alike, by the distance of the first of them.
        var moves: [CGVector] = [.zero]
        for case let distance? in distances where distance.isAMove {
            if !moves.contains(where: { move in Self.length(from: move, to: distance.vector) <= Self.tolerance }) { moves.append(distance.vector) }
        }
        guard moves.count > 1 else { return drawing }
        var moveIndex = 0
        // A stroke without an annotation shows no ink; it goes with the one before it, of which the eraser cut it.
        let firstKnown = distances.lazy.compactMap { distance in distance }.first
        if let firstKnown { moveIndex = Self.indexOfNearest(to: firstKnown.vector, among: moves) }
        let moveIndexes = distances.map { distance in
            if let distance { moveIndex = Self.indexOfNearest(to: distance.vector, among: moves) }
            return moveIndex
        }
        var placedStrokes = strokes
        for index in moves.indices.dropFirst() {
            let movedIndexes = moveIndexes.indices.filter { strokeIndex in moveIndexes[strokeIndex] == index }
            let translation = CGAffineTransform(translationX: moves[index].dx, y: moves[index].dy)
            let moved = PKDrawing(strokes: movedIndexes.map { strokeIndex in strokes[strokeIndex] }).transformed(using: translation).strokes
            for (strokeIndex, stroke) in zip(movedIndexes, moved) { placedStrokes[strokeIndex] = stroke }
        }
        return PKDrawing(strokes: placedStrokes)
    }

    /// How far a stroke's ink is from where the drawing has it, in the drawing's coordinates.
    private struct Distance {
        let vector: CGVector
        /// Whether the ink was surely moved, rather than written a little otherwise.
        let isAMove: Bool
    }

    /// How far the crop box moved the page's corner, if the page was whole when its ink was written.
    private var wholePageMove: CGVector {
        CGVector(dx: mediaBox.minX - cropBox.minX, dy: cropBox.maxY - mediaBox.maxY)
    }

    /// Whether any stroke is elsewhere than its annotation, told without converting the strokes of an ordinary page.
    private func mayHoldMovedInk(_ strokes: [PKStroke], annotationBounds: [CGRect?], on page: PageCoordinates) -> Bool {
        let sampleStride = max(1, strokes.count / Self.convertedSampleCount)
        for (strokeIndex, stroke) in strokes.enumerated() {
            guard let bounds = annotationBounds[strokeIndex] else { continue }
            if strokeIndex % sampleStride != 0, Self.seemsInPlace(stroke, annotationMiddle: Self.middle(of: bounds, on: page)) { continue }
            if distance(of: stroke, to: bounds, on: page)?.isAMove == true { return true }
        }
        return false
    }

    /// Whether the annotation is where the stroke's points are, or else its own bounds. PencilKit works out a stroke's
    /// bounds when they are first asked for, which takes four times as long as looking at its points.
    private static func seemsInPlace(_ stroke: PKStroke, annotationMiddle: CGPoint) -> Bool {
        if stroke.mask == nil, let firstLocation = stroke.path.first?.location {
            var minimumX = firstLocation.x, maximumX = firstLocation.x, minimumY = firstLocation.y, maximumY = firstLocation.y
            for point in stroke.path {
                let location = point.location
                minimumX = min(minimumX, location.x); maximumX = max(maximumX, location.x)
                minimumY = min(minimumY, location.y); maximumY = max(maximumY, location.y)
            }
            let middle = CGPoint(x: (minimumX + maximumX) / 2, y: (minimumY + maximumY) / 2).applying(stroke.transform)
            if isNear(middle, annotationMiddle) { return true }
        }
        let shownBounds = stroke.renderBounds
        return isNear(CGPoint(x: shownBounds.midX, y: shownBounds.midY), annotationMiddle)
    }

    private static func isNear(_ point: CGPoint, _ otherPoint: CGPoint) -> Bool {
        abs(point.x - otherPoint.x) <= toleranceBeforeConverting && abs(point.y - otherPoint.y) <= toleranceBeforeConverting
    }

    /// Nil for a stroke that shows no ink.
    private func distance(of stroke: PKStroke, to annotationBounds: CGRect, on page: PageCoordinates) -> Distance? {
        guard let portableStroke = PDFPageInkTracker.portableStroke(for: stroke, name: "", coordinates: page) else { return nil }
        let inkBounds = PDFInkAnnotationFactory.annotationBounds(of: portableStroke)
        let annotationMiddle = Self.middle(of: annotationBounds, on: page), inkMiddle = Self.middle(of: inkBounds, on: page)
        let vector = CGVector(dx: annotationMiddle.x - inkMiddle.x, dy: annotationMiddle.y - inkMiddle.y)
        let length = Self.length(from: .zero, to: vector)
        // The whole page's corner instead of the cropped one's: a page cropped once since the ink was written on it.
        let wholePageMove = wholePageMove, lengthToWholePageMove = Self.length(from: vector, to: wholePageMove)
        if Self.length(from: .zero, to: wholePageMove) > Self.tolerance, lengthToWholePageMove <= Self.tolerance, lengthToWholePageMove < length {
            return Distance(vector: wholePageMove, isAMove: true)
        }
        // Any other move leaves the ink its size. Ink of another size was written by an older version or from another
        // app's notebook, whose outline differs from the one made here by up to a stroke's width.
        let leeway = Self.toleranceBeforeConverting + CGFloat(portableStroke.width)
        let sizeDifference = max(abs(annotationBounds.width - inkBounds.width), abs(annotationBounds.height - inkBounds.height))
        let isAMove = sizeDifference <= Self.sameInkTolerance ? length > Self.tolerance : length > leeway && sizeDifference <= leeway
        return Distance(vector: vector, isAMove: isAMove)
    }

    private static func middle(of pageBounds: CGRect, on page: PageCoordinates) -> CGPoint {
        page.overlayPoint(fromPDF: CGPoint(x: pageBounds.midX, y: pageBounds.midY))
    }

    private static func length(from start: CGVector, to end: CGVector) -> CGFloat {
        hypot(end.dx - start.dx, end.dy - start.dy)
    }

    private static func indexOfNearest(to vector: CGVector, among moves: [CGVector]) -> Int {
        moves.indices.min { first, second in length(from: vector, to: moves[first]) < length(from: vector, to: moves[second]) } ?? 0
    }
}

extension PDFCombinedInkGroup {
    /// The bounds of the group's remaining strokes by name, read from the bytes of the file where the plan found each, as
    /// the shown page holds only the first. PDFKit takes a fifth of a second to read a densely written page.
    func strokeBoundsInFile() -> [String: CGRect] {
        fileData.withUnsafeBytes { bytes in
            var scanner = PDFSyntaxScanner(bytes: bytes)
            var boundsByName: [String: CGRect] = [:]
            for stroke in remainingStrokes {
                guard let name = stroke.name, stroke.rectangleOffset > 0, stroke.rectangleOffset < bytes.count else { continue }
                scanner.position = stroke.rectangleOffset
                if let rectangle = scanner.readRectangle() { boundsByName[name] = rectangle }
            }
            return boundsByName
        }
    }
}

private extension PDFSyntaxScanner {
    /// The array of four numbers at the position; nil for anything else.
    mutating func readRectangle() -> CGRect? {
        guard bytes[position] == UInt8(ascii: "[") else { return nil }
        position += 1
        var coordinates: [Double] = []
        while coordinates.count < 4 {
            guard let coordinate = readKeyword().flatMap(Double.init), coordinate.isFinite else { return nil }
            coordinates.append(coordinate)
        }
        return CGRect(x: min(coordinates[0], coordinates[2]), y: min(coordinates[1], coordinates[3]),
                      width: abs(coordinates[2] - coordinates[0]), height: abs(coordinates[3] - coordinates[1]))
    }
}
