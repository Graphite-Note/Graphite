/**
 * File: PDFPaperChange.swift
 * --------------------------
 * Layer: Apple
 * Description: A page drawn on other paper, in its size or another: the paper fills the page as it is shown, and the
 *              page's ink, markup, links and text boxes stay where they are from its top-left corner.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import CoreGraphics
import PDFKit

/// A page put on other paper by Change Template: the page's PDF, and whether it was made larger than asked to hold what
/// is on it.
public struct PDFPaperChangeResult: Sendable {
    public let pageData: Data
    public let grewToFitWriting: Bool
}

/// Draws one PDF page filling a box, and puts a page's annotations on other paper (Change Template in a page's menu).
public enum PDFPaperChange {
    /// A one-page PDF whose page box is `pageBox` (its origin kept, so annotations of a page with that box stay in place),
    /// filled by the first page of `sourcePageData` as that page is shown, scaled to cover the page as it is shown when
    /// turned `pageRotation` degrees clockwise, centred, its overflow cut off, drawn as vectors.
    public static func pageData(filling pageBox: CGRect, turnedBy pageRotation: Int = 0, withPageOf sourcePageData: Data) throws -> Data {
        guard let provider = CGDataProvider(data: sourcePageData as CFData), let source = CGPDFDocument(provider),
              let sourcePage = source.page(at: 1) else { throw MyPaperTemplateError.notAPDF }
        let sourceBox = sourcePage.getBoxRect(.cropBox)
        let sourceQuarterTurns = quarterTurns(of: Int(sourcePage.rotationAngle))
        let pageQuarterTurns = quarterTurns(of: pageRotation)
        let sourceShownSize = sourceQuarterTurns % 2 == 0 ? sourceBox.size : CGSize(width: sourceBox.height, height: sourceBox.width)
        let pageShownSize = pageQuarterTurns % 2 == 0 ? pageBox.size : CGSize(width: pageBox.height, height: pageBox.width)
        guard pageShownSize.width > 0, pageShownSize.height > 0, sourceShownSize.width > 0, sourceShownSize.height > 0 else {
            throw MyPaperTemplateError.notDrawn
        }
        let scale = max(pageShownSize.width / sourceShownSize.width, pageShownSize.height / sourceShownSize.height)
        var mediaBox = pageBox
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output), let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw MyPaperTemplateError.notDrawn
        }
        context.beginPDFPage(nil)
        context.clip(to: pageBox)
        context.translateBy(x: pageBox.midX, y: pageBox.midY)
        // The page is shown turned clockwise; its paper is drawn turned the other way, so it shows upright.
        context.rotate(by: CGFloat(pageQuarterTurns) * .pi / 2)
        context.scaleBy(x: scale, y: scale)
        // The source is drawn as it is shown: turned clockwise by its own rotation.
        context.rotate(by: -CGFloat(sourceQuarterTurns) * .pi / 2)
        context.translateBy(x: -sourceBox.midX, y: -sourceBox.midY)
        context.drawPDFPage(sourcePage)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    /// The size a page is shown in: its crop box, turned by its rotation.
    public static func shownSize(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return quarterTurns(of: page.rotation) % 2 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    /// The first page of `pageData` (a page as saving writes it) on other paper, in `requestedSize` points (nil keeps its
    /// size). The page keeps its top-left corner: a bigger page gains room to the right and below, and a page smaller than
    /// what shows on it grows to hold it (`grewToFitWriting`). Every annotation (ink with Graphite's record to edit it again,
    /// markup, links, text boxes, pictures) stays where it was, unchanged: the box moves, not them. A page turned by
    /// Rotate keeps its size. `paper` makes the paper's page for the size the page gets; what was printed on the page goes.
    public static func pageData(changingPaperOf pageData: Data, to requestedSize: CGSize? = nil,
                                paper: (CGSize) throws -> Data) throws -> PDFPaperChangeResult {
        guard let document = PDFDocument(data: pageData), let page = document.page(at: 0) else { throw MyPaperTemplateError.notAPDF }
        PDFAnnotationInFile.remember(on: [page])
        let cropBox = page.bounds(for: .cropBox)
        // The page as it is shown; what lies outside its crop box was never seen.
        var pageBox = cropBox
        var grewToFitWriting = false
        let changesSize = requestedSize.map { size in page.rotation % 360 == 0 && size.width > 0 && size.height > 0 } ?? false
        if changesSize, let requestedSize {
            // What shows on the page: ink drawn past an edge was cut off before and does not make the page grow.
            let writing = page.annotations.reduce(CGRect.null) { union, annotation in union.union(annotation.bounds) }.intersection(cropBox)
            let neededWidth = writing.isNull ? 0 : writing.maxX - cropBox.minX
            let neededHeight = writing.isNull ? 0 : cropBox.maxY - writing.minY
            let width = max(requestedSize.width, neededWidth.rounded(.up))
            let height = max(requestedSize.height, neededHeight.rounded(.up))
            grewToFitWriting = width > requestedSize.width || height > requestedSize.height
            pageBox = CGRect(x: cropBox.minX, y: cropBox.maxY - height, width: width, height: height)
        }
        let rotation = changesSize ? 0 : page.rotation
        let paperPageData = try paper(changesSize ? pageBox.size : shownSize(of: page))
        let filledData = try Self.pageData(filling: pageBox, turnedBy: rotation, withPageOf: paperPageData)
        guard let filled = PDFDocument(data: filledData), let paperPage = filled.page(at: 0) else { throw MyPaperTemplateError.notDrawn }
        // Inside the page's own document, so the annotations move between pages PDFKit writes together.
        document.insert(paperPage, at: 1)
        guard let changedPage = document.page(at: 1) else { throw MyPaperTemplateError.notDrawn }
        changedPage.setBounds(pageBox, for: .mediaBox)
        changedPage.setBounds(pageBox, for: .cropBox)
        changedPage.rotation = rotation
        for annotation in page.annotations {
            // PDFKit forgets the keys it does not know of an annotation added again; Graphite's are set again.
            let graphiteValues = PDFPageManager.graphiteAnnotationKeys.compactMap { key in
                annotation.value(forAnnotationKey: key).map { value in (key, value) }
            }
            page.removeAnnotation(annotation)
            changedPage.addAnnotation(annotation)
            for (key, value) in graphiteValues { annotation.setValue(value, forAnnotationKey: key) }
        }
        document.removePage(at: 0)
        PDFPageManager.preserveGraphiteKeysThroughPageTreeRewrite(in: document)
        guard let changedData = PDFPageManager.writtenData(of: document) else { throw MyPaperTemplateError.notDrawn }
        return PDFPaperChangeResult(pageData: changedData, grewToFitWriting: grewToFitWriting)
    }

    private static func quarterTurns(of rotation: Int) -> Int {
        ((rotation % 360 + 360) % 360) / 90
    }
}
