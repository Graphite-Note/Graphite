/**
 * File: NotabilityPagePlanner.swift
 * ---------------------------------
 * Layer: Planning
 * Description: Plans a page of a Notability note: its paper, ink, shapes, pictures and text.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */
import CoreGraphics
import Foundation

/// Plans a page of a Notability note for Graphite (`Docs/Goodnotes-Notability-import-phase-3-design.md`, steps 1
/// to 3). The note is one continuous document; each page is a PDF page of Notability's export size, showing the
/// document from `topInUnits` down, with x = 0 at 15.9375 points from the page's left edge and `pointsPerUnit` points
/// per unit (`Docs/Notability-format.md`, Coordinates and pages). The page is an imported PDF page when the note has
/// one for it, and the note's paper otherwise, ruled as Notability rules it; a curve becomes PencilKit points along
/// its cubic chain, its width the curve's width times the knot's factor, and is cut where it leaves the page; a straight
/// line shape becomes an editable line, and a curved one ink in its place among the curves. The typed text starts on the first page and flows onto the
/// next ones (`NotabilityTextPlanner`).
public enum NotabilityPagePlanner {
    private static let white = NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)
    private static let black = NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1)

    private struct PageTransform {
        let topInUnits: Double
        let pointsPerUnit: Double

        func point(_ unitPoint: CGPoint) -> CGPoint {
            CGPoint(x: NotabilityPageGeometry.leftInsetPoints + unitPoint.x * pointsPerUnit, y: (unitPoint.y - topInUnits) * pointsPerUnit)
        }
    }

    /// - Parameter writingTimes: When the note's curves were written during its recordings (`NotabilityRecordingPlanner`).
    ///   Every piece of a curve cut at the page's edges has its curve's time.
    public static func plan(_ page: NotabilityPage, note: NotabilityNote,
                            writingTimes: [ImportedTimedElement: ImportedWritingTime] = [:]) -> ImportedPageOutcome {
        var tally = ImportReportTally()
        guard let pageSize = note.pageGeometry.exportPageSizeInPoints, let pointsPerUnit = note.pageGeometry.pointsPerUnit else {
            tally.add(.pageGeometryUnknown)
            return .leftOut(sourcePageNumber: page.pageNumber, report: tally.report)
        }
        let transform = PageTransform(topInUnits: page.topInUnits, pointsPerUnit: pointsPerUnit)
        var background = background(of: page.pageNumber, note: note, tally: &tally)
        let stacked = stacking(of: page, transform: transform, geometry: note.pageGeometry, pageHeightInPoints: pageSize.height,
                               writingTimes: writingTimes, tally: &tally).stacked(tally: &tally)
        var flowingText: ImportedFlowingText?
        if page.pageNumber == 1 {
            if note.reflowState == .reflowable { tally.add(.pageWidthAssumed) }
            var continuationTally = ImportReportTally()
            let continuationBackground = Self.background(of: Int.max, note: note, tally: &continuationTally)
            flowingText = NotabilityTextPlanner.flowingText(of: note.typedText, pageSize: pageSize, pointsPerUnit: pointsPerUnit,
                                                            continuationBackground: continuationBackground, tally: &tally)
        }
        let recordedPaperColor = paperColor(of: note)
        if isWithoutItsPDFFile(page.pageNumber, note: note) {
            // The ink was written on the PDF's page: the note's own paper stays only where that ink shows on it.
            let visiblePaperColor = ImportedReplacementPaper.color(recordedPaperColor: recordedPaperColor, strokes: stacked.strokes, objects: stacked.objects,
                                                                   textBoxes: [], flowingText: flowingText?.runs ?? [])
            if visiblePaperColor != recordedPaperColor { background = .plainColor(visiblePaperColor) }
        }
        return .planned(ImportedPagePlan(sourcePageNumber: page.pageNumber, sizeInPoints: pageSize, background: background,
                                         recordedPaperColor: recordedPaperColor, strokes: stacked.strokes,
                                         objectsUnderInk: stacked.objectsUnderInk, objectsOverInk: stacked.objectsOverInk,
                                         countedPositionsUnderInk: stacked.countedPositionsUnderInk,
                                         countedPositionsOverInk: stacked.countedPositionsOverInk, flowingText: flowingText,
                                         isBookmarked: isBookmarked(page.pageNumber, note: note), report: tally.report))
    }

    /// The page's pictures, which Notability draws under all ink, then its curves in drawing order, each shape just before
    /// the first curve its `drawnBeforeCurveIndex` does not pass (a shape drawn after the page's last curve comes last). A
    /// shape that is not a line, or has no width, is counted as left out. What reaches beyond the note's pages is named once
    /// for the whole note (`NotabilityNoteReader.contentBeyondPages`), not on each page it is on.
    private static func stacking(of page: NotabilityPage, transform: PageTransform, geometry: NotabilityPageGeometry, pageHeightInPoints: Double,
                                 writingTimes: [ImportedTimedElement: ImportedWritingTime], tally: inout ImportReportTally) -> ImportedInkStacking {
        var stacking = ImportedInkStacking()
        for picture in pictures(of: page, transform: transform) { stacking.add(.picture(picture)) }
        var pendingShapes = page.shapes.enumerated().sorted { first, second in
            (first.element.drawnBeforeCurveIndex, first.offset) < (second.element.drawnBeforeCurveIndex, second.offset)
        }.map(\.element)[...]
        let placement = NotabilityPagePlacement(geometry: geometry)
        func drawShapes(before curveIndex: Int?) {
            while let shape = pendingShapes.first, curveIndex.map({ index in shape.drawnBeforeCurveIndex <= index }) ?? true {
                pendingShapes.removeFirst()
                add(shape, to: &stacking, transform: transform, pageHeightInPoints: pageHeightInPoints, tally: &tally,
                    isNamedElsewhere: placement.reachesBeyondPages(NotabilityPagePlacement.verticalExtent(of: shape)))
            }
        }
        for curve in page.curves {
            drawShapes(before: curve.index)
            if case .unknown(let rawStyle) = curve.style { tally.add(.notabilityReadingIssue(.curveStyleUnknown(rawStyle: rawStyle))) }
            if curve.style == .highlighter { tally.count(.highlighter) }
            let planned = NotabilityCurveSampling.strokes(for: curve, transform: transform.point, pointsPerUnit: transform.pointsPerUnit,
                                                          pageHeightInPoints: pageHeightInPoints)
            let isNamedElsewhere = placement.reachesBeyondPages(NotabilityPagePlacement.verticalExtent(of: curve))
            let writingTime = writingTimes[.curve(curve.index)]
            for stroke in tally.usableStrokes(of: planned, isNamedElsewhere: isNamedElsewhere) { stacking.add(stroke.written(at: writingTime)) }
        }
        drawShapes(before: nil)
        return stacking
    }

    private static func add(_ shape: NotabilityShape, to stacking: inout ImportedInkStacking, transform: PageTransform, pageHeightInPoints: Double,
                            tally: inout ImportReportTally, isNamedElsewhere: Bool) {
        let plan = NotabilityShapeSampling.plan(for: shape, transform: transform.point, pointsPerUnit: transform.pointsPerUnit,
                                                pageHeightInPoints: pageHeightInPoints)
        switch plan {
        case nil:
            tally.count(.element(.shape))
            return
        case .editable(let line)?: stacking.add(line, tally: &tally)
        case .ink(let reason)?:
            tally.count(.shapeAsInk(reason))
            let strokes = NotabilityShapeSampling.strokes(for: shape, transform: transform.point, pointsPerUnit: transform.pointsPerUnit,
                                                          pageHeightInPoints: pageHeightInPoints) ?? []
            for stroke in tally.usableStrokes(of: strokes, isNamedElsewhere: isNamedElsewhere) { stacking.add(stroke) }
        }
        // The unit of Notability's dash pattern is not known (no dashed shape in the samples), so the line is solid.
        if !(shape.dashPattern ?? []).isEmpty { tally.count(.dashes) }
    }

    /// The page's pictures by `zIndex`, the lowest first (pictures of one index keep the note's order). The frame is the shown
    /// (cropped) part's origin and size; the crop is in the image's pixels, which the export draws stretched to fill it.
    private static func pictures(of page: NotabilityPage, transform: PageTransform) -> [ImportedPicture] {
        let ordered = page.pictures.enumerated().sorted { first, second in
            (first.element.zIndex, first.offset) < (second.element.zIndex, second.offset)
        }
        return ordered.map { _, picture in
            let origin = transform.point(picture.origin)
            let size = CGSize(width: picture.size.width * transform.pointsPerUnit, height: picture.size.height * transform.pointsPerUnit)
            return ImportedPicture(file: ImportedSourceFile(path: picture.file), frame: CGRect(origin: origin, size: size),
                                   rotationRadiansClockwise: picture.rotationRadiansClockwise, cropRectangleInPixels: picture.cropRectangle,
                                   isFlippedHorizontally: picture.isFlippedHorizontally, isFlippedVertically: picture.isFlippedVertically)
        }
    }

    /// Notability keeps a bookmark only on a page made from an imported PDF's page.
    private static func isBookmarked(_ pageNumber: Int, note: NotabilityNote) -> Bool {
        note.importedPDFPages.contains { importedPage in importedPage.documentPageNumber == pageNumber && importedPage.isBookmarked }
    }

    private static func paperColor(of note: NotabilityNote) -> NotebookImportColor {
        note.paper.identifier == .legacyBlack ? black : white
    }

    /// The page was made from a PDF's page, and the note names no file for that PDF.
    private static func isWithoutItsPDFFile(_ pageNumber: Int, note: NotabilityNote) -> Bool {
        let importedPage = note.importedPDFPages.first { importedPage in importedPage.documentPageNumber == pageNumber }
        return importedPage.map { importedPage in importedPage.pdfFile == nil } ?? false
    }

    private static func background(of pageNumber: Int, note: NotabilityNote, tally: inout ImportReportTally) -> ImportedPageBackground {
        if let importedPage = note.importedPDFPages.first(where: { importedPage in importedPage.documentPageNumber == pageNumber }) {
            if let pdfFile = importedPage.pdfFile { return .pdfPage(ImportedSourceFile(path: pdfFile), pageNumber: importedPage.pdfPageNumber ?? 1) }
            tally.add(.backgroundFileMissing)
        }
        let paperColor = paperColor(of: note)
        if let ruledPaper = NotabilityPaperRuling.ruledPaper(lineStyle: note.paper.lineStyle, geometry: note.pageGeometry, paperColor: paperColor) {
            return .ruledPaper(ruledPaper)
        }
        if case .unknown? = note.paper.lineStyle { tally.add(.paperRulingNotDrawn) }
        return .plainColor(paperColor)
    }
}
