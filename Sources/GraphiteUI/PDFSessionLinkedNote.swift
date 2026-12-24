/**
 * File: PDFSessionLinkedNote.swift
 * --------------------------------
 * Layer: UI
 * Description: The text a PDF's page gets for a note made from it (New Linked Note): the note's name in a text box that
 *              links to the note, at the top of the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics
import Foundation
import PDFKit
import GraphiteApple
import GraphiteCore

extension PDFSession {
    /// The room between a note's link and the page's edges, and between two such links, in points of the page as shown.
    private static let linkedNoteMarginPoints: CGFloat = 24
    private static let linkedNoteGapPoints: CGFloat = 6
    /// Links are looked for a free place over this much of the page's height; a page full of text boxes there gets the
    /// link at its top, over them, from where it can be moved.
    private static let linkedNoteSearchedHeightFraction: CGFloat = 0.5

    /// Writes the note's name at the page's top left as the page is shown, under the text boxes that are there, linking
    /// to the note: a text box with a standard `/Link` over its text, which every PDF reader shows and follows. One step
    /// "Add Linked Note" of the history; undoing it leaves the note.
    func addNoteLink(titled title: String, address: URL, on page: PDFPage) throws {
        // The looks a text box starts with, not the last one given: a link among the page's writing reads the same each time.
        var attributes = PDFTextBoxDefaults.original.attributes
        attributes.link = address
        attributes.isUnderlined = true
        if let linkColor = PDFTextColor(hex: GraphiteTheme.defaultAccentHex) { attributes.color = linkColor }
        let cropBox = page.bounds(for: .cropBox)
        let isTurned = (page.rotation / 90) % 2 != 0
        let shownSize = isTurned ? CGSize(width: cropBox.height, height: cropBox.width) : cropBox.size
        let shownPage = PDFShownPage(cropBox: cropBox, rotationDegrees: page.rotation, frameInView: CGRect(origin: .zero, size: shownSize),
                                     viewIsFlipped: true)
        func box(atShownHeight top: CGFloat) -> PDFTextBox {
            let corner = shownPage.pagePoint(ofViewPoint: CGPoint(x: Self.linkedNoteMarginPoints, y: top))
            var box = newTextBox(at: corner, on: page, style: PDFTextBoxDefaults(attributes: attributes, boxStyle: .plain))
            box.runs = [PDFTextRun(text: title, attributes: attributes)]
            return PDFTextBoxLayout.fitted(box)
        }
        let boxesThere = textBoxes(on: page).map(\.annotationBounds)
        let highest = box(atShownHeight: Self.linkedNoteMarginPoints)
        let step = max(CGFloat(highest.height), 1) + Self.linkedNoteGapPoints
        let heights = stride(from: Self.linkedNoteMarginPoints, to: shownSize.height * Self.linkedNoteSearchedHeightFraction, by: step)
        let freeBox = heights.lazy.map(box(atShownHeight:)).first { candidate in
            !boxesThere.contains { bounds in bounds.intersects(candidate.annotationBounds) }
        }
        try changeTextBox(from: nil, to: freeBox ?? highest, on: historyPage(for: page), actionName: "Add Linked Note")
    }
}
