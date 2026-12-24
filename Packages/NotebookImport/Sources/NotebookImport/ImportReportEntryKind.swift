/**
 * File: ImportReportEntryKind.swift
 * ---------------------------------
 * Layer: Planning
 * Description: The kinds of import report entries, for grouping and ordering a report.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import Foundation

/// What an import report entry tells the person importing, for grouping and ordering a report.
public enum ImportReportCategory: Sendable, Hashable, CaseIterable {
    /// Kept, but not as the source shows it: a highlighter drawn normally, a shape drawn as ink.
    case simplified
    /// Not in the imported notebook: tape, text boxes, a picture whose file is missing, a whole page.
    case leftOut
    /// Something the reader does not know or could not read; the rest of the notebook was read.
    case readingIssue
}

/// An `ImportReportEntry` without its count: entries of one kind on several pages are one line of a report's summary.
public enum ImportReportEntryKind: Sendable, Hashable {
    case highlighterNotMultiplied, pencilTextureNotKept, tapeLeftOut, olderVaryingWidthInkLeftOut, olderVaryingWidthInkTraced, dashesNotKept
    case shapesDrawnAsInk(ImportShapeAsInkReason)
    case stackedUnderInk(ImportedPageObject.Kind), stackedOverInk(ImportedPageObject.Kind)
    case elementsNotYetConverted(ImportElementKind)
    case textStylesNotKept, fontsReplaced, stickyNotesAsTextBoxes, textBoxesNotPlaced, pageWidthAssumed
    case pointsFarOutsidePageLeftOut, strokesBeyondPagesLeftOut, picturesBeyondPagesLeftOut
    case animatedPicturesKeptStill, pictureFilesMissing, picturesNotDecodable
    case recordingFilesMissing, recordingsNotCopied, recordingTimingNotKept, outlineEntriesWithoutPage
    case paperRulingNotDrawn, pageSizeAdjusted, pageWithoutPaper, backgroundFileMissing, pageGeometryUnknown
    case goodnotesReadingIssue(GoodnotesReadingIssue)
    case notabilityReadingIssue(NotabilityReadingIssue)

    public var category: ImportReportCategory {
        switch self {
        case .highlighterNotMultiplied, .pencilTextureNotKept, .olderVaryingWidthInkTraced, .shapesDrawnAsInk, .dashesNotKept, .stackedUnderInk,
             .stackedOverInk, .animatedPicturesKeptStill, .paperRulingNotDrawn, .pageSizeAdjusted, .textStylesNotKept, .fontsReplaced,
             .stickyNotesAsTextBoxes, .pageWidthAssumed:
            .simplified
        case .tapeLeftOut, .olderVaryingWidthInkLeftOut, .elementsNotYetConverted, .textBoxesNotPlaced, .pictureFilesMissing, .picturesNotDecodable,
             .recordingFilesMissing, .pointsFarOutsidePageLeftOut, .strokesBeyondPagesLeftOut, .picturesBeyondPagesLeftOut,
             .recordingsNotCopied, .recordingTimingNotKept, .outlineEntriesWithoutPage, .pageWithoutPaper, .backgroundFileMissing, .pageGeometryUnknown:
            .leftOut
        case .goodnotesReadingIssue, .notabilityReadingIssue:
            .readingIssue
        }
    }
}

extension ImportReportEntry {
    public var kind: ImportReportEntryKind {
        switch self {
        case .highlighterNotMultiplied: .highlighterNotMultiplied
        case .pencilTextureNotKept: .pencilTextureNotKept
        case .tapeLeftOut: .tapeLeftOut
        case .olderVaryingWidthInkLeftOut: .olderVaryingWidthInkLeftOut
        case .olderVaryingWidthInkTraced: .olderVaryingWidthInkTraced
        case .shapesDrawnAsInk(let reason, _): .shapesDrawnAsInk(reason)
        case .dashesNotKept: .dashesNotKept
        case .elementsNotYetConverted(let elementKind, _): .elementsNotYetConverted(elementKind)
        case .textStylesNotKept: .textStylesNotKept
        case .fontsReplaced: .fontsReplaced
        case .stickyNotesAsTextBoxes: .stickyNotesAsTextBoxes
        case .textBoxesNotPlaced: .textBoxesNotPlaced
        case .pageWidthAssumed: .pageWidthAssumed
        case .stackedUnderInk(let objectKind, _): .stackedUnderInk(objectKind)
        case .stackedOverInk(let objectKind, _): .stackedOverInk(objectKind)
        case .pointsFarOutsidePageLeftOut: .pointsFarOutsidePageLeftOut
        case .strokesBeyondPagesLeftOut: .strokesBeyondPagesLeftOut
        case .picturesBeyondPagesLeftOut: .picturesBeyondPagesLeftOut
        case .animatedPicturesKeptStill: .animatedPicturesKeptStill
        case .pictureFilesMissing: .pictureFilesMissing
        case .picturesNotDecodable: .picturesNotDecodable
        case .recordingFilesMissing: .recordingFilesMissing
        case .recordingsNotCopied: .recordingsNotCopied
        case .recordingTimingNotKept: .recordingTimingNotKept
        case .outlineEntriesWithoutPage: .outlineEntriesWithoutPage
        case .paperRulingNotDrawn: .paperRulingNotDrawn
        case .pageSizeAdjusted: .pageSizeAdjusted
        case .pageWithoutPaper: .pageWithoutPaper
        case .backgroundFileMissing: .backgroundFileMissing
        case .pageGeometryUnknown: .pageGeometryUnknown
        case .goodnotesReadingIssue(let issue): .goodnotesReadingIssue(issue)
        case .notabilityReadingIssue(let issue): .notabilityReadingIssue(issue)
        }
    }

    /// How many strokes, elements, pictures or recordings the entry is about; nil for an entry that is about the page or
    /// the notebook as a whole.
    public var count: Int? {
        switch self {
        case .highlighterNotMultiplied(let count), .pencilTextureNotKept(let count), .tapeLeftOut(let count), .olderVaryingWidthInkLeftOut(let count),
             .olderVaryingWidthInkTraced(let count), .shapesDrawnAsInk(_, let count), .dashesNotKept(let count), .elementsNotYetConverted(_, let count),
             .textStylesNotKept(let count), .fontsReplaced(let count), .stickyNotesAsTextBoxes(let count), .textBoxesNotPlaced(let count),
             .stackedUnderInk(_, let count), .stackedOverInk(_, let count), .pointsFarOutsidePageLeftOut(let count), .strokesBeyondPagesLeftOut(let count),
             .picturesBeyondPagesLeftOut(let count), .animatedPicturesKeptStill(let count), .pictureFilesMissing(let count),
             .picturesNotDecodable(let count), .recordingFilesMissing(let count), .recordingsNotCopied(let count), .recordingTimingNotKept(let count),
             .outlineEntriesWithoutPage(let count):
            count
        case .paperRulingNotDrawn, .pageSizeAdjusted, .pageWithoutPaper, .backgroundFileMissing, .pageGeometryUnknown, .pageWidthAssumed,
             .goodnotesReadingIssue, .notabilityReadingIssue:
            nil
        }
    }
}
