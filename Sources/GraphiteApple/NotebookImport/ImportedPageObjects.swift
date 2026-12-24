/**
 * File: ImportedPageObjects.swift
 * -------------------------------
 * Layer: Apple
 * Description: Puts an imported page's pictures, editable shapes and text boxes on its PDF page, under the ink or over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore
import NotebookImport

/// Puts a page's imported pictures (`ImportedPagePictures`), shapes (`PDFShape`) and text boxes (`ImportedPageText`) on
/// its PDF page in the plan's order.
/// The order of a page's annotations is their stacking (invariant M-14), so the objects under the ink are placed before
/// the page's ink is added, and those over it after (M-15).
enum ImportedPageObjects {
    enum Side {
        case underInk, overInk
    }

    /// What became of a page's pictures, shapes and text boxes.
    struct Placed: Equatable {
        var pictureCount = 0
        var shapeCount = 0
        var picturesLeftOut = ImportedPagePictures.LeftOut()
        var text = ImportedPageText.Placed()
        /// The positions of the pictures and text boxes left out, in the plan's objects under the ink and over it.
        var leftOutPositionsUnderInk: Set<Int> = []
        var leftOutPositionsOverInk: Set<Int> = []

        mutating func add(_ other: Placed) {
            pictureCount += other.pictureCount
            shapeCount += other.shapeCount
            picturesLeftOut.add(other.picturesLeftOut)
            text.add(other.text)
            leftOutPositionsUnderInk.formUnion(other.leftOutPositionsUnderInk)
            leftOutPositionsOverInk.formUnion(other.leftOutPositionsOverInk)
        }

        mutating func leaveOutObject(at position: Int, _ side: Side) {
            switch side {
            case .underInk: leftOutPositionsUnderInk.insert(position)
            case .overInk: leftOutPositionsOverInk.insert(position)
            }
        }
    }

    static func place(_ objects: [ImportedPageObject], _ side: Side, onPageAt pageIndex: Int, of document: PDFDocument, pageSize: CGSize,
                      sourceFiles: any ImportSourceFiles) throws -> Placed {
        var placed = Placed()
        guard !objects.isEmpty, let page = document.page(at: pageIndex) else { return placed }
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: pageSize)
        let pictures = ImportedPagePictures(document: document, pageIndex: pageIndex, coordinates: coordinates, sourceFiles: sourceFiles)
        for (position, object) in objects.enumerated() {
            switch object {
            case .picture(let picture):
                switch try autoreleasepool(invoking: { try pictures.place(picture, side) }) {
                case .placed: placed.pictureCount += 1
                case .fileMissing:
                    placed.picturesLeftOut.missingFileCount += 1
                    placed.leaveOutObject(at: position, side)
                case .notDecodable:
                    placed.picturesLeftOut.notDecodableCount += 1
                    placed.leaveOutObject(at: position, side)
                }
            case .shape(let shape):
                // The planner gives no polygon or line with corners that has too few or too many of them.
                guard let pageShape = pdfShape(shape, coordinates: coordinates) else { continue }
                // A shape is added on top of what the page has, which is under the ink until the ink is there.
                try PDFPageManager.apply(.addShape(page: pageIndex, shape: pageShape), to: document, drawsInkOutlines: true)
                placed.shapeCount += 1
            case .textBox(let textBox):
                let text = try ImportedPageText.place([textBox], onPageAt: pageIndex, of: document, pageSize: pageSize)
                placed.text.add(text)
                if text.notPlacedCount > 0 { placed.leaveOutObject(at: position, side) }
            }
        }
        return placed
    }

    /// The page's report with the pictures left out here counted as such, and neither they nor the text boxes left out as
    /// stacked under the ink or over it.
    static func report(of plan: ImportedPagePlan, placed: Placed) -> [ImportReportEntry] {
        let leftOutUnderInk = plan.countedPositionsUnderInk.intersection(placed.leftOutPositionsUnderInk)
        let leftOutOverInk = plan.countedPositionsOverInk.intersection(placed.leftOutPositionsOverInk)
        func count(of kind: ImportedPageObject.Kind, at positions: Set<Int>, in objects: [ImportedPageObject]) -> Int {
            positions.count { position in objects.indices.contains(position) && objects[position].kind == kind }
        }
        let entries = plan.report.compactMap { entry -> ImportReportEntry? in
            if case .stackedUnderInk(let kind, let counted) = entry {
                let remaining = counted - count(of: kind, at: leftOutUnderInk, in: plan.objectsUnderInk)
                return remaining > 0 ? .stackedUnderInk(kind: kind, count: remaining) : nil
            }
            if case .stackedOverInk(let kind, let counted) = entry {
                let remaining = counted - count(of: kind, at: leftOutOverInk, in: plan.objectsOverInk)
                return remaining > 0 ? .stackedOverInk(kind: kind, count: remaining) : nil
            }
            return entry
        }
        return ImportedPagePictures.report(entries, adding: placed.picturesLeftOut)
    }

    /// The shape in PDF page space. The plan keeps the middle of a box's border, and PDFKit draws a border inside its
    /// annotation's rectangle, so a box is given half its line's width more on every side; a line, a polygon and a polyline
    /// are drawn on their points. Nil for a polygon or polyline without enough points.
    static func pdfShape(_ shape: ImportedShape, coordinates: PageCoordinates) -> PDFShape? {
        let kind: PDFShapeKind = switch shape.kind {
        case .rectangle: .rectangle
        case .oval: .oval
        case .line: .line
        case .polygon: .polygon
        case .polyline: .polyline
        }
        let scale = coordinates.cropBox.width / coordinates.overlaySize.width
        let lineWidth = shape.lineWidth * scale
        let opacity = PDFShapeOpacity(line: shape.lineColor.alpha, inside: shape.fillColor?.alpha ?? shape.lineColor.alpha)
        if kind.hasVertices {
            return PDFShape(kind: kind, vertices: shape.vertices.map(coordinates.pdfPoint(fromOverlay:)), borderColor: color(shape.lineColor),
                            fillColor: shape.fillColor.map(color), lineWidth: lineWidth, dashLengths: shape.dashLengths.map { length in length * scale },
                            opacity: opacity)
        }
        var start = coordinates.pdfPoint(fromOverlay: shape.start), end = coordinates.pdfPoint(fromOverlay: shape.end)
        if !kind.isSegment {
            let outer = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
                .insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
            start = CGPoint(x: outer.minX, y: outer.minY)
            end = CGPoint(x: outer.maxX, y: outer.maxY)
        }
        return PDFShape(kind: kind, start: start, end: end, borderColor: color(shape.lineColor), fillColor: shape.fillColor.map(color),
                        lineWidth: lineWidth, dashLengths: shape.dashLengths.map { length in length * scale }, opacity: opacity)
    }

    private static func color(_ color: NotebookImportColor) -> PDFTextColor {
        PDFTextColor(red: color.red, green: color.green, blue: color.blue)
    }
}
