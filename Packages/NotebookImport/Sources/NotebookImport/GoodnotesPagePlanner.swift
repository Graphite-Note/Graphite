/**
 * File: GoodnotesPagePlanner.swift
 * --------------------------------
 * Layer: Planning
 * Description: Plans a Goodnotes page: its paper, ink, shapes, pictures and text boxes.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */
import CoreGraphics
import Foundation

/// Plans a Goodnotes page for Graphite (`Docs/Goodnotes-Notability-import-phase-3-design.md`, steps 1 to 4 and 8): the
/// page is its paper's size in points, its background the paper's PDF page (template paper and imported PDFs alike),
/// its ink the strokes' center lines sampled into PencilKit points, its shapes and fills editable shapes where Graphite
/// has them (`GoodnotesShapePlanner`), its pictures their files placed and turned (`GoodnotesPicturePlanner`), and its
/// typed text, sticky notes included, text boxes (`GoodnotesTextPlanner`).
/// Goodnotes units are 6/11 of a point with the same origin and direction as the page canvas, so a unit position times
/// 6/11 is the point position. Highlighter strokes come after all other ink, where
/// Goodnotes draws them.
public enum GoodnotesPagePlanner {
    static let pointsPerUnit = 6.0 / 11.0

    /// `pageNumber` is the page's place in the notebook, from 1; `writingTimes` is when its elements were written during the
    /// notebook's recordings (`GoodnotesRecordingPlanner`).
    public static func plan(_ page: GoodnotesPage, pageNumber: Int,
                            writingTimes: [ImportedTimedElement: ImportedWritingTime] = [:]) -> ImportedPageOutcome {
        var tally = ImportReportTally()
        for issue in page.issues { tally.add(.goodnotesReadingIssue(issue)) }
        // Paper without a size is as good as none: the writer refuses such a page, which would cost the notebook's other pages.
        guard let paper = page.descriptor.paper, paper.sizeInPoints.width.isFinite, paper.sizeInPoints.height.isFinite,
              paper.sizeInPoints.width > 0, paper.sizeInPoints.height > 0 else {
            tally.add(.pageWithoutPaper)
            return .leftOut(sourcePageNumber: pageNumber, report: tally.report)
        }
        let pageScale = ImportedPageScale(fitting: paper.sizeInPoints)
        if pageScale.pageSize != paper.sizeInPoints { tally.add(.pageSizeAdjusted) }
        var content = plannedContent(of: page.elements, writingTimes: writingTimes, tally: &tally)
        if pageScale.factor != 1 {
            content = (pageScale.stacking(content.stacking), content.textBoxes.map(pageScale.textBox), content.tapes.map(pageScale.tape))
        }
        let background: ImportedPageBackground
        if let file = paper.attachment?.file {
            background = .pdfPage(ImportedSourceFile(path: file), pageNumber: Int(clamping: paper.pdfPageNumber))
        } else {
            // Goodnotes records no paper colour: it is in the PDF that is missing.
            background = .plainColor(ImportedReplacementPaper.color(recordedPaperColor: nil, strokes: content.stacking.strokes,
                                                                    objects: content.stacking.objects, textBoxes: content.textBoxes, flowingText: []))
            tally.add(.backgroundFileMissing)
        }
        return .planned(ImportedPagePlan(sourcePageNumber: pageNumber, sizeInPoints: pageScale.pageSize, background: background,
                                         strokes: content.stacking.strokes, objectsUnderInk: content.stacking.objectsUnderInk,
                                         objectsOverInk: content.stacking.objectsOverInk,
                                         countedPositionsUnderInk: content.stacking.countedPositionsUnderInk,
                                         countedPositionsOverInk: content.stacking.countedPositionsOverInk,
                                         textBoxes: content.textBoxes, tapes: content.tapes,
                                         isBookmarked: page.descriptor.isBookmarked, report: tally.report))
    }

    /// The page's ink, pictures and shapes stacked as Graphite stacks them, and its text boxes in drawing order. Goodnotes
    /// has one drawing order for everything; in Graphite a page's ink is one layer, so each picture and shape goes under
    /// it or over it (`ImportedInkStacking`), and text boxes are over both.
    /// Only ink keeps when it was written; the report counts the other timed elements.
    private static func plannedContent(of elements: [GoodnotesElement], writingTimes: [ImportedTimedElement: ImportedWritingTime],
                                       tally: inout ImportReportTally)
        -> (stacking: ImportedInkStacking.Stacked, textBoxes: [ImportedTextBox], tapes: [ImportedTape]) {
        var stacking = ImportedInkStacking()
        var textBoxes: [ImportedTextBox] = [], tapes: [ImportedTape] = []
        let filledOutlines = GoodnotesShapePlanner.filledOutlines(among: elements)
        for element in elements {
            let writingTime = writingTimes[.element(element.identifier)]
            var keepsWritingTime = false
            defer { if writingTime != nil, !keepsWritingTime { tally.count(.writingTimeNotKept) } }
            switch element.content {
            case .stroke(let stroke):
                // Over all the rest: what Goodnotes drew on top of the strip shows once it is uncovered.
                if let tape = GoodnotesTapePlanner.tape(for: stroke) {
                    if tape.isNearThePage { tapes.append(tape) } else { tally.count(.pointsFarOutsidePage) }
                    break
                }
                // Drawn with its fill, at the fill's place.
                guard !filledOutlines.outlineIdentifiers.contains(element.identifier) else { break }
                keepsWritingTime = add(stroke, writtenAt: writingTime, to: &stacking, tally: &tally)
            case .picture(let picture):
                guard let plannedPicture = GoodnotesPicturePlanner.picture(for: picture, tally: &tally) else { break }
                stacking.add(.picture(plannedPicture))
            case .shapeFill(let fill):
                guard let shape = filledOutlines.shapeByFillIdentifier[element.identifier] ?? GoodnotesShapePlanner.borderlessShape(for: fill) else {
                    tally.count(.element(.shapeFill))
                    break
                }
                stacking.add(shape, tally: &tally)
            case .textBox(let textBox):
                if let plannedBox = GoodnotesTextPlanner.textBox(for: textBox, tally: &tally) { textBoxes.append(plannedBox) } else { tally.count(.textBoxNotPlaced) }
            case .rtfTextBox(let textBox): textBoxes.append(GoodnotesTextPlanner.textBox(for: textBox))
            case .stickyNote(let stickyNote): textBoxes.append(GoodnotesTextPlanner.textBox(for: stickyNote, tally: &tally))
            case .rtfTextElement: tally.count(.element(.textWithoutFrame))
            case .unknown: tally.count(.element(.unknownKind))
            }
        }
        return (stacking.stacked(tally: &tally), textBoxes, tapes)
    }

    /// Adds what a stroke draws, a shape or ink, a highlighter's over all other ink; true for ink, which keeps when it was written.
    private static func add(_ stroke: GoodnotesStroke, writtenAt writingTime: ImportedWritingTime?, to stacking: inout ImportedInkStacking,
                            tally: inout ImportReportTally) -> Bool {
        switch GoodnotesStrokePlanner.content(of: stroke, tally: &tally) {
        case .shape(let shape):
            stacking.add(shape, tally: &tally)
            return false
        case .ink(let strokes):
            let usable = tally.usableStrokes(of: strokes)
            for planned in usable { stacking.add(planned.written(at: writingTime), isOverAllOtherInk: stroke.isHighlighter) }
            return !usable.isEmpty
        }
    }
}
