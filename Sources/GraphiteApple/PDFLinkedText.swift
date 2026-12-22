/**
 * File: PDFLinkedText.swift
 * -------------------------
 * Layer: Apple
 * Description: Text on a PDF page that a link can name, from a selection or a highlight, and the lines a link's
 *              rectangle stands for when it is followed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteCore
import PDFKit

/// Selected or marked text of a PDF, as its links and quotes need it. The PDF is not changed
/// to make one.
public struct PDFLinkedText: Equatable {
    /// Zero-based.
    public let pageIndex: Int
    /// The rectangle a link to the text names, in the page's space.
    public let region: CGRect
    /// Empty for a mark on a page without text, such as a scan.
    public let text: String

    public init(pageIndex: Int, region: CGRect, text: String) {
        self.pageIndex = pageIndex
        self.region = region
        self.text = text
    }

    /// Selected text, at the page it starts on: a link names one page, so the text selected
    /// on the pages after it is in `text` only. Nil without selected text.
    public init?(selection: PDFSelection, in document: PDFDocument) {
        guard let text = selection.string, !text.isEmpty, let firstPage = selection.pages.first else { return nil }
        let pageIndex = document.index(for: firstPage)
        let region = selection.bounds(for: firstPage)
        guard pageIndex != NSNotFound, !region.isNull, region.width > 0, region.height > 0 else { return nil }
        self.init(pageIndex: pageIndex, region: region, text: text)
    }

    /// The text under a highlight, underline or strikethrough. Its region is the
    /// annotation's own rectangle, which PDF++ reads too.
    public init?(mark: PDFAnnotation, on page: PDFPage, in document: PDFDocument) {
        let pageIndex = document.index(for: page)
        guard PDFMarkupKind(annotationType: mark.type) != nil, pageIndex != NSNotFound, mark.bounds.width > 0, mark.bounds.height > 0 else { return nil }
        self.init(pageIndex: pageIndex, region: mark.bounds, text: Self.selection(of: mark, on: page)?.string ?? "")
    }

    public var place: PDFLinkPlace? { PDFLinkPlace(pageNumber: pageIndex + 1, region: region) }

    /// How far inside a marked line its first and last characters are looked for, in points.
    private static let markEdgeInset: CGFloat = 1

    /// The marked text as a selection, from the start of its first line to the end of its
    /// last, so a selected mark shows as exactly its text selected. A rectangle's selection
    /// took in whole lines of text around it.
    public static func selection(of mark: PDFAnnotation, on page: PDFPage) -> PDFSelection? {
        let lineRectangles = PDFMarkup.lineRectangles(of: mark)
        guard let firstLine = lineRectangles.first, let lastLine = lineRectangles.last else { return nil }
        // A mark's lines run one way; a last line of one short word is too short to tell by itself.
        let direction = lineRectangles.lazy.map(page.markupLineDirection(of:)).first { lineDirection in lineDirection != .leftToRight } ?? .leftToRight
        let markedText = switch direction {
        case .leftToRight:
            page.selection(from: CGPoint(x: firstLine.minX + markEdgeInset, y: firstLine.midY),
                           to: CGPoint(x: lastLine.maxX - markEdgeInset, y: lastLine.midY))
        case .bottomToTop:
            page.selection(from: CGPoint(x: firstLine.midX, y: firstLine.minY + markEdgeInset),
                           to: CGPoint(x: lastLine.midX, y: lastLine.maxY - markEdgeInset))
        case .topToBottom:
            page.selection(from: CGPoint(x: firstLine.midX, y: firstLine.maxY - markEdgeInset),
                           to: CGPoint(x: lastLine.midX, y: lastLine.minY + markEdgeInset))
        }
        // A turned mark of a letter or two is no taller than wide, which leaves its direction unknown: its rectangle's text.
        if lineRectangles.count == 1, (markedText?.string ?? "").isEmpty { return page.selection(for: firstLine) }
        return markedText
    }
}

/// What a link's rectangle stands for on a page as it is now.
public struct PDFLinkedRegion: Equatable {
    /// In the page's space, within the page.
    public let bounds: CGRect
    /// The lines of the highlight at the rectangle, or the rectangle itself.
    public let lines: [CGRect]
    /// Whether an annotation is at the rectangle: a highlight, or a rectangle or note
    /// another application drew.
    public let isAnnotated: Bool

    /// A written rectangle is rounded to whole points, and a file read back differs in the
    /// last digits.
    private static let edgeTolerance: CGFloat = 1.5

    /// The highlight, underline or strikethrough at `region`, else any annotation there,
    /// else the region alone. Nil when the region is not on the page.
    public init?(_ region: CGRect, on page: PDFPage) {
        let shownRegion = region.intersection(page.bounds(for: .cropBox))
        guard !shownRegion.isNull, shownRegion.width > 0, shownRegion.height > 0 else { return nil }
        bounds = shownRegion
        let annotationsThere = page.annotations.filter { annotation in Self.isNear(annotation.bounds, region) }
        let mark = annotationsThere.last { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }
        lines = mark.map(PDFMarkup.lineRectangles(of:)) ?? [shownRegion]
        isAnnotated = !annotationsThere.isEmpty
    }

    /// What a link's place stands for on a page: its annotation while the page still has one
    /// at `annotationRectangle` (`PDFAnnotationObjectLookup`), else its rectangle. Nil for a
    /// place without either, whose link shows its page.
    public init?(_ place: PDFLinkPlace, annotationRectangle: CGRect?, on page: PDFPage) {
        if let annotationRectangle, let annotated = PDFLinkedRegion(annotationRectangle, on: page), annotated.isAnnotated {
            self = annotated
            return
        }
        guard let region = place.region.flatMap({ region in PDFLinkedRegion(region, on: page) }) else { return nil }
        self = region
    }

    /// The text beside and above a highlight shown with it in an embed, in points.
    private static let marginAroundAnnotation = CGSize(width: 24, height: 20)

    /// The part of the page an embed of the region shows: a highlight with some of the text
    /// around it, and any other rectangle, such as a figure cropped in PDF++, as it is.
    public func shownBounds(on page: PDFPage) -> CGRect {
        guard isAnnotated else { return bounds }
        return bounds.insetBy(dx: -Self.marginAroundAnnotation.width, dy: -Self.marginAroundAnnotation.height).intersection(page.bounds(for: .cropBox))
    }

    private static func isNear(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) <= edgeTolerance && abs(first.minY - second.minY) <= edgeTolerance
            && abs(first.maxX - second.maxX) <= edgeTolerance && abs(first.maxY - second.maxY) <= edgeTolerance
    }
}
