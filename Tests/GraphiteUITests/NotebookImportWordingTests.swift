/**
 * File: NotebookImportWordingTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What a notebook import's report says about text boxes, shapes, and elements between strokes.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import XCTest
import NotebookImport
@testable import GraphiteUI

final class NotebookImportWordingTests: XCTestCase {
    private func sentence(_ kind: ImportReportEntryKind, count: Int = 2) -> String {
        NotebookImportWording.line(ImportReportSummaryLine(kind: kind, totalCount: count, occurrenceCount: count, pageNumbers: [3]))
    }

    /// HUNT-219: the report said text was left out until Graphite had text on PDF pages, which it has. The import now
    /// converts text into text boxes, and the report says only what the boxes could not keep.
    func testLeftOutTextIsNotBlamedOnGraphiteLackingTextOnPDFPages() {
        let textLines = [sentence(.elementsNotYetConverted(.textWithoutFrame)), sentence(.textStylesNotKept), sentence(.fontsReplaced),
                         sentence(.stickyNotesAsTextBoxes), sentence(.textBoxesNotPlaced)]
        for line in textLines {
            XCTAssertFalse(line.contains("until Graphite has"), line)
            XCTAssertFalse(line.contains("does not convert"), line)
        }
        XCTAssertEqual(sentence(.stickyNotesAsTextBoxes, count: 1),
                       "Sticky notes made text boxes with their colour, without their author's name: 1 note, page 3.")
        XCTAssertEqual(NotebookImportWording.reason(.noPages), "The notebook has no page Graphite can import.")
    }

    func testTheReportSaysWhyAShapeIsInkAndWhereAnElementBetweenStrokesWent() {
        XCTAssertEqual(sentence(.shapesDrawnAsInk(.turned)), "Ovals at an angle drawn as ink: 2 shapes, page 3.")
        XCTAssertEqual(sentence(.shapesDrawnAsInk(.curved), count: 1), "Curved lines drawn as ink: 1 shape, page 3.")
        XCTAssertEqual(sentence(.stackedUnderInk(.picture)), "Pictures between strokes, now under all the ink: 2 pictures, page 3.")
        XCTAssertEqual(sentence(.stackedOverInk(.shape), count: 1), "Filled shapes between strokes, now over all the ink: 1 shape, page 3.")
        XCTAssertEqual(sentence(.olderVaryingWidthInkTraced), "Ink of an older Goodnotes redrawn from its outline: 2 strokes, page 3.")
        XCTAssertEqual(sentence(.stackedOverInk(.textBox), count: 1), "Text boxes with a fill between strokes, now over all the ink: 1 text box, page 3.")
        let reasons = ImportShapeAsInkReason.allCases.map { reason in sentence(.shapesDrawnAsInk(reason)) }
        XCTAssertEqual(Set(reasons).count, ImportShapeAsInkReason.allCases.count, "Each reason has its own words: \(reasons)")
    }

    func testInkAndPicturesOfADamagedNoteLeftOutAreNamed() {
        XCTAssertEqual(sentence(.pointsFarOutsidePageLeftOut, count: 1), "Points far outside the page left out of the ink: 1 stroke, page 3.")
        let ofTheWholeNote = [ImportReportEntryKind.strokesBeyondPagesLeftOut, .picturesBeyondPagesLeftOut].map { kind in
            NotebookImportWording.line(ImportReportSummaryLine(kind: kind, totalCount: 2, occurrenceCount: 1, pageNumbers: []))
        }
        XCTAssertEqual(ofTheWholeNote, ["Strokes, or parts of them, far beyond the note's pages left out: 2 strokes.",
                                        "Pictures far beyond the note's pages left out: 2 pictures."])
    }

    func testAPageBroughtIntoThePDFSizesIsNamed() {
        XCTAssertEqual(NotebookImportWording.line(ImportReportSummaryLine(kind: .pageSizeAdjusted, totalCount: nil, occurrenceCount: 1, pageNumbers: [3])),
                       "Pages of a size PDF does not allow made smaller or larger, with everything on them: 1 page, page 3.")
    }
}
