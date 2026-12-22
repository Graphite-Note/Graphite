/**
 * File: PDFCroppedPageInk.swift
 * -----------------------------
 * Layer: Apple
 * Description: Finds that another app cropped a PDF page after Graphite wrote ink on it, and moves the strokes of the
 *              drawing kept for editing that ink to where the ink is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import CoreGraphics
import PDFKit
import PencilKit
import GraphiteCore

/// What tells whether a page was cropped after its ink was written: where each stroke of the ink is on the page, and the
/// page's boxes.
///
/// The drawing kept for editing a page's ink counts from the top-left corner of the page as it was shown when it was
/// written, while the ink's annotations are placed on the page itself. Another app that crops the page (Preview's Crop)
/// moves that corner and leaves the annotations, so the drawing would show the ink beside where it is, and a stroke
/// written next would be saved there.
///
/// Each stroke is placed by its own annotation: versions of Graphite that did not place the ink went on writing on such
/// pages, so one drawing can hold strokes from before the crop, which have to move, and from after it, which are right.
struct PDFCroppedPageInk: Sendable, Equatable {
    /// The bounds of the strokes' annotations, in the page's space, by stroke name. Of a group the shown page holds
    /// combined, those of its first stroke and of the strokes written since.
    let strokeBounds: [String: CGRect]
    let combinedInkGroup: PDFCombinedInkGroup?
    let cropBox: CGRect
    let mediaBox: CGRect

    /// Two places this close are the same: older versions of Graphite wrote a stroke's width, and so its bounds, a little
    /// otherwise.
    private static let tolerance: CGFloat = 1

    static func == (leftInk: Self, rightInk: Self) -> Bool {
        leftInk.strokeBounds == rightInk.strokeBounds && leftInk.combinedInkGroup === rightInk.combinedInkGroup
            && leftInk.cropBox == rightInk.cropBox && leftInk.mediaBox == rightInk.mediaBox
    }

    /// The drawing with the strokes written while the page was whole moved to where the page's ink is, when the page is
    /// cropped now; otherwise the drawing as it is.
    func placed(_ drawing: PKDrawing, strokeNames: [String]) -> PKDrawing {
        let rightward = cropBox.minX - mediaBox.minX, downward = mediaBox.maxY - cropBox.maxY
        let strokes = drawing.strokes
        guard abs(rightward) > Self.tolerance || abs(downward) > Self.tolerance, strokeNames.count == strokes.count,
              let wholePage = try? PageCoordinates(cropBox: mediaBox, overlaySize: mediaBox.size) else { return drawing } // A page without a size.
        let isCroppedSinceWritten = zip(strokes, strokeNames).contains { stroke, name in
            guard let annotationBounds = strokeBounds[name] else { return false }
            // The stroke's own bounds, known without converting it, tell nearly every stroke that is in place.
            let shownBounds = stroke.renderBounds
            let middle = wholePage.pdfPoint(fromOverlay: CGPoint(x: shownBounds.midX, y: shownBounds.midY))
            guard Self.isNearerOnWholePage(middle, to: annotationBounds, rightward: rightward, downward: downward),
                  let writtenMiddle = Self.inkMiddle(of: stroke, on: wholePage) else { return false }
            return abs(writtenMiddle.x - annotationBounds.midX) <= Self.tolerance && abs(writtenMiddle.y - annotationBounds.midY) <= Self.tolerance
        }
        guard isCroppedSinceWritten else { return drawing }

        let allStrokeBounds = strokeBounds.merging(combinedInkGroup?.strokeBoundsInFile() ?? [:]) { bounds, _ in bounds }
        let movedStrokes = drawing.transformed(using: CGAffineTransform(translationX: -rightward, y: -downward)).strokes
        // A stroke without an annotation shows no ink; it goes with the one before it, of which the eraser cut it.
        var isMoved = true
        return PKDrawing(strokes: strokes.indices.map { strokeIndex in
            if let annotationBounds = allStrokeBounds[strokeNames[strokeIndex]], let middle = Self.inkMiddle(of: strokes[strokeIndex], on: wholePage) {
                isMoved = Self.isNearerOnWholePage(middle, to: annotationBounds, rightward: rightward, downward: downward)
            }
            return isMoved ? movedStrokes[strokeIndex] : strokes[strokeIndex]
        })
    }

    /// The middle of a stroke's ink as its annotation is written on a page that shows all of itself.
    private static func inkMiddle(of stroke: PKStroke, on wholePage: PageCoordinates) -> CGPoint? {
        guard let portableStroke = PDFPageInkTracker.portableStroke(for: stroke, name: "", coordinates: wholePage) else { return nil }
        let inkBounds = PDFInkAnnotationFactory.inkBounds(of: portableStroke)
        return CGPoint(x: inkBounds.midX, y: inkBounds.midY)
    }

    /// Whether a stroke, whose middle is at `middle` when the drawing counts from the whole page's corner, is nearer to its
    /// annotation there than when it counts from the cropped page's.
    private static func isNearerOnWholePage(_ middle: CGPoint, to annotationBounds: CGRect, rightward: CGFloat, downward: CGFloat) -> Bool {
        hypot(middle.x - annotationBounds.midX, middle.y - annotationBounds.midY)
            < hypot(middle.x + rightward - annotationBounds.midX, middle.y - downward - annotationBounds.midY)
    }
}

extension PDFCombinedInkGroup {
    /// The bounds of the group's strokes by name, read from the file, as the shown page holds only the first. Reading a
    /// densely written page takes a moment, so it is read only when the page is found cropped.
    func strokeBoundsInFile() -> [String: CGRect] {
        guard let page = PDFDocument(data: fileData)?.page(at: filePageIndex) else { return [:] }
        let namedBounds = page.annotations.compactMap { annotation -> (String, CGRect)? in
            guard annotation.value(forAnnotationKey: PDFPageManager.groupKey) as? String == group else { return nil }
            return annotation.persistentName.map { name in (name, annotation.bounds) }
        }
        return Dictionary(namedBounds) { bounds, _ in bounds }
    }
}
