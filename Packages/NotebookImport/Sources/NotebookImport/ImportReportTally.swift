/**
 * File: ImportReportTally.swift
 * -----------------------------
 * Layer: Planning
 * Description: Gathers a page's report entries and counts while it is planned.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import Foundation

/// Gathers a page's report while it is planned: counted kinds (strokes of an ink, elements of a kind) become one
/// entry each with their count, and every other entry is kept once, in first-reported order.
struct ImportReportTally {
    enum CountedKind: Hashable {
        case highlighter, pencil, tape, olderVaryingWidthInkLeftOut, olderVaryingWidthInkTraced, dashes, animatedPicture, pictureFileMissing
        case shapeAsInk(ImportShapeAsInkReason), stackedUnderInk(ImportedPageObject.Kind), stackedOverInk(ImportedPageObject.Kind)
        case textStyle, stickyNote, textBoxNotPlaced, pointsFarOutsidePage, writingTimeNotKept
        case element(ImportElementKind)
    }

    private var counts: [CountedKind: Int] = [:]
    private var countedOrder: [CountedKind] = []
    private var entries: [ImportReportEntry] = []

    mutating func count(_ kind: CountedKind) {
        if counts[kind] == nil { countedOrder.append(kind) }
        counts[kind, default: 0] += 1
    }

    mutating func add(_ entry: ImportReportEntry) {
        if !entries.contains(entry) { entries.append(entry) }
    }

    /// The strokes one stroke of the source became, without the points of a damaged source (`keepingUsableSamples`). The
    /// source's stroke is counted once when it had any, unless the report names it elsewhere.
    mutating func usableStrokes(of strokes: [ImportedStroke], isNamedElsewhere: Bool = false) -> [ImportedStroke] {
        let usable = strokes.compactMap { stroke in stroke.keepingUsableSamples() }
        func sampleCount(of strokes: [ImportedStroke]) -> Int { strokes.reduce(0) { sum, stroke in sum + stroke.samples.count } }
        if !isNamedElsewhere, sampleCount(of: usable) < sampleCount(of: strokes) { count(.pointsFarOutsidePage) }
        return usable
    }

    var report: [ImportReportEntry] {
        entries + countedOrder.map { kind in Self.entry(for: kind, count: counts[kind] ?? 0) }
    }

    private static func entry(for kind: CountedKind, count: Int) -> ImportReportEntry {
        switch kind {
        case .highlighter: .highlighterNotMultiplied(strokeCount: count)
        case .pencil: .pencilTextureNotKept(strokeCount: count)
        case .tape: .tapeLeftOut(strokeCount: count)
        case .olderVaryingWidthInkTraced: .olderVaryingWidthInkTraced(strokeCount: count)
        case .olderVaryingWidthInkLeftOut: .olderVaryingWidthInkLeftOut(strokeCount: count)
        case .dashes: .dashesNotKept(strokeCount: count)
        case .stackedUnderInk(let objectKind): .stackedUnderInk(kind: objectKind, count: count)
        case .stackedOverInk(let objectKind): .stackedOverInk(kind: objectKind, count: count)
        case .animatedPicture: .animatedPicturesKeptStill(count: count)
        case .pictureFileMissing: .pictureFilesMissing(count: count)
        case .shapeAsInk(let reason): .shapesDrawnAsInk(reason: reason, count: count)
        case .textStyle: .textStylesNotKept(runCount: count)
        case .stickyNote: .stickyNotesAsTextBoxes(count: count)
        case .textBoxNotPlaced: .textBoxesNotPlaced(count: count)
        case .pointsFarOutsidePage: .pointsFarOutsidePageLeftOut(strokeCount: count)
        case .writingTimeNotKept: .recordingTimingNotKept(timedElementCount: count)
        case .element(let elementKind): .elementsNotYetConverted(kind: elementKind, count: count)
        }
    }
}
