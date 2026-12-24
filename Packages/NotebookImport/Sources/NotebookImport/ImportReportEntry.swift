/**
 * File: ImportReportEntry.swift
 * -----------------------------
 * Layer: Planning
 * Description: The facts of an import report: what was simplified or left out.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import Foundation

/// Something an import simplified or left out on a page: a typed fact, worded by the import report's presenter.
public enum ImportReportEntry: Sendable, Hashable {
    /// Highlighter strokes that Goodnotes multiplies over other ink; Graphite draws them normally, so colours under
    /// them look lighter.
    case highlighterNotMultiplied(strokeCount: Int)
    /// Pencil strokes, whose texture Goodnotes draws and PencilKit's pencil does not reproduce.
    case pencilTextureNotKept(strokeCount: Int)
    /// Tape that is not one straight strip of one width, the only tape Graphite has.
    case tapeLeftOut(strokeCount: Int)
    /// Goodnotes' older varying-width ink, whose center line is not decoded, with an outline that is not a pen's.
    case olderVaryingWidthInkLeftOut(strokeCount: Int)
    /// Goodnotes' older varying-width ink, its center line and widths measured from its outline (`OutlineCenterLine`).
    case olderVaryingWidthInkTraced(strokeCount: Int)
    /// Shapes drawn as ink strokes along their outline, because Graphite has no editable shape like them.
    case shapesDrawnAsInk(reason: ImportShapeAsInkReason, count: Int)
    /// Dashed strokes, drawn solid: PencilKit has no dashed ink.
    case dashesNotKept(strokeCount: Int)
    /// Elements of a kind the import does not convert (shapes it cannot draw, fills, text without a frame).
    case elementsNotYetConverted(kind: ImportElementKind, count: Int)
    /// Runs of typed text in a style Graphite's text boxes do not draw (strike-through, raised or lowered text, a
    /// see-through colour, line spacing, or another style of a Goodnotes text box whose runs' ranges are not known),
    /// drawn without it.
    case textStylesNotKept(runCount: Int)
    /// Runs of typed text in a font this device does not have, drawn in Helvetica; the text box keeps the font's name,
    /// so a device that has it draws it.
    case fontsReplaced(runCount: Int)
    /// Goodnotes sticky notes, written as text boxes with the note's colour, without the author's name Goodnotes prints
    /// at the bottom: Graphite has no sticky notes.
    case stickyNotesAsTextBoxes(count: Int)
    /// Text boxes that could not be placed (a size or position that is not a number, more text than one box holds, or text
    /// that does not read); they are left out.
    case textBoxesNotPlaced(count: Int)
    /// Pictures or filled shapes the source draws over some of the ink they cover and under the rest. All ink of a page is
    /// one layer in Graphite: these are under all of it, since that leaves less ink wrong (`ImportedInkStacking`).
    case stackedUnderInk(kind: ImportedPageObject.Kind, count: Int)
    /// The same, over all of the page's ink.
    case stackedOverInk(kind: ImportedPageObject.Kind, count: Int)
    /// Strokes with points of a damaged source far outside the page, or that are not a number: they are drawn without them.
    case pointsFarOutsidePageLeftOut(strokeCount: Int)
    /// Strokes that go on, or lie whole, beyond any page a note has (`NotabilityPagePlacement.greatestPageNumber`): that
    /// part of a damaged note is left out.
    case strokesBeyondPagesLeftOut(count: Int)
    /// Pictures beyond any page a note has; they are left out.
    case picturesBeyondPagesLeftOut(count: Int)
    /// Animated pictures (GIFs), kept as their first frame in the PDF.
    case animatedPicturesKeptStill(count: Int)
    /// Pictures whose image file is not in the notebook; they are left out.
    case pictureFilesMissing(count: Int)
    /// Pictures whose file is not an image that can be decoded, such as a damaged one; they are left out.
    case picturesNotDecodable(count: Int)
    /// Recordings whose audio file the notebook does not name; they are left out.
    case recordingFilesMissing(count: Int)
    /// Recordings the notebook has that could not be copied into the vault (a file that is not MPEG-4 audio, a damaged
    /// one, a full disk); they are left out.
    case recordingsNotCopied(count: Int)
    /// Elements timed against a recording whose timing is not kept: text, pictures and shapes, which have no date in
    /// Graphite as ink has, and anything timed against a recording the notebook does not hold.
    case recordingTimingNotKept(timedElementCount: Int)
    /// Outline entries whose page is not in the imported notebook, such as a deleted page or one left out; they are
    /// left out.
    case outlineEntriesWithoutPage(count: Int)
    /// A paper ruling the import does not describe, drawn as plain paper.
    case paperRulingNotDrawn
    /// The page is larger or smaller than PDF allows (3 to 14,400 points a side): it was brought into that range with
    /// everything on it.
    case pageSizeAdjusted
    /// The page has no paper record, so its size and background are not known; it is left out.
    case pageWithoutPaper
    /// The PDF under the page is not in the notebook, or it is damaged, locked with a password or too short; the page is
    /// plain paper its ink shows on.
    case backgroundFileMissing
    /// A Notability note whose page size is not known (a paper size not described); its pages are left out.
    case pageGeometryUnknown
    /// A Notability note whose text reflows to the device that opens it, so it stores no page width: laid out at the
    /// width of a note made on a Mac, as Notability's export on a Mac lays it out.
    case pageWidthAssumed
    /// The reader listed something it does not know or skipped on this page.
    case goodnotesReadingIssue(GoodnotesReadingIssue)
    case notabilityReadingIssue(NotabilityReadingIssue)
}

public enum ImportElementKind: Sendable, Hashable {
    case shape, shapeFill, picture
    /// Goodnotes' typed text with no frame (element kind 12), whose purpose is not known: there is no place for it.
    case textWithoutFrame
    /// A Goodnotes element of a kind the reader does not know.
    case unknownKind
    /// A Goodnotes stroke whose path layout the reader does not know.
    case strokeInUnknownLayout
}
