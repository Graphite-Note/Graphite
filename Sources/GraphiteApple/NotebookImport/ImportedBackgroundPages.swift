/**
 * File: ImportedBackgroundPages.swift
 * -----------------------------------
 * Layer: Apple
 * Description: The PDF page under an imported page's ink: a copy or a drawing of the source PDF's page, ruled paper or
 *              plain paper.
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

/// Makes the PDF page under an imported page's ink, of the plan's size, from its background. Lives for one write.
///
/// A page of a source PDF whose crop box already has the plan's size and is not turned is copied as it is, with its
/// annotations. Any other is drawn into a new page of the plan's size, stretched along each axis to fill it and turned
/// upright, since the plan's positions are in the page as shown; that page's annotations become part of its content.
///
/// Source PDFs are read through `ImportSourceFiles` and the bytes of the most recently used are kept, so a notebook
/// whose pages all use one template PDF reads it once. Each page is taken from a document opened for it alone:
/// PDFKit's copies of one page share a single list of annotations with that page and with each other, so a page copied
/// from the template a second time would carry every annotation already added to the first copy (the ink, pictures and
/// text of the pages before it).
///
/// A page whose source PDF the notebook does not hold, or that is damaged, locked with a password or too short, gets
/// plain paper its ink shows on (`ImportedReplacementPaper`), as a page whose plan names no PDF does: a background must
/// not cost the notebook its handwriting.
struct ImportedBackgroundPages {
    /// A page's paper as it was made.
    struct Paper {
        let page: PDFPage
        /// Whether the page is plain paper because its own background could not be read.
        let replacesUnreadableBackground: Bool
        /// Where the links lead in the notebook's PDF, for a page taken from it as it is.
        var linkTargets: PDFLinkTargets?
    }

    /// Source PDFs whose bytes are kept at once; the least recently used is let go first.
    static let maximumOpenSourceDocuments = 4
    /// Sizes closer than this, in points, are the same size: rounding in the source's units.
    static let sizeTolerancePoints = 0.01

    private let sourceFiles: any ImportSourceFiles
    /// The bytes of source PDFs known to open, without their links when many pages hold some, and where the links lead; the
    /// most recently used last.
    private var openSourceDocuments: [(file: ImportedSourceFile, contents: Data, linkTargets: PDFLinkTargets)] = []
    /// Source PDFs that did not open, so a notebook whose pages all name one reads it once.
    private var unreadableFiles: Set<ImportedSourceFile> = []

    init(sourceFiles: any ImportSourceFiles) {
        self.sourceFiles = sourceFiles
    }

    /// - Parameter flowingText: Gives the typed text that flows onto the page from an earlier one or starts on it; asked only
    ///   for a page without its own background, as laying the text out up to the page takes time.
    mutating func paper(for plan: ImportedPagePlan, pageIndex: Int, flowingText: () -> [PDFTextRun] = { [] }) throws -> Paper {
        let size = plan.sizeInPoints
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            throw NotebookImportWriterError.unusablePageSize(pageIndex: pageIndex, sizeInPoints: size)
        }
        switch Self.backgroundShowingTheText(of: plan, flowingText: flowingText) {
        case .plainColor(let color):
            return Paper(page: try plainPage(color, size: size, pageIndex: pageIndex), replacesUnreadableBackground: false)
        case .ruledPaper(let ruledPaper):
            return Paper(page: try generatedPage(Self.paper(for: ruledPaper, size: size), pageIndex: pageIndex), replacesUnreadableBackground: false)
        case .pdfPage(let file, let pageNumber):
            do {
                return try sourcePaper(numbered: pageNumber, of: file, size: size, pageIndex: pageIndex)
            } catch is NotebookImportWriterError {
                // Every way the notebook's PDF cannot give the page: the caller reports the plain paper drawn instead.
                let paperColor = Self.replacementPaperColor(for: plan, flowingText: flowingText())
                return Paper(page: try plainPage(paperColor, size: size, pageIndex: pageIndex), replacesUnreadableBackground: true)
            }
        }
    }

    /// The plan's background. The planner chose the paper of a page whose PDF the notebook does not name without the text
    /// only the platform can read or lay out: with such text on the page, it is chosen again.
    private static func backgroundShowingTheText(of plan: ImportedPagePlan, flowingText: () -> [PDFTextRun]) -> ImportedPageBackground {
        guard plan.report.contains(.backgroundFileMissing) else { return plan.background }
        if case .pdfPage = plan.background { return plan.background }
        let flowingRuns = flowingText()
        let hasOlderTextBoxes = plan.textBoxes.contains { textBox in if case .rtf = textBox.content { true } else { false } }
        guard hasOlderTextBoxes || !flowingRuns.isEmpty else { return plan.background }
        let paperColor = replacementPaperColor(for: plan, flowingText: flowingRuns)
        // The note's own lines stay where the writing shows on its paper.
        if case .ruledPaper = plan.background, paperColor == plan.recordedPaperColor { return plan.background }
        return .plainColor(paperColor)
    }

    private static func replacementPaperColor(for plan: ImportedPagePlan, flowingText: [PDFTextRun]) -> NotebookImportColor {
        func importedRuns(_ runs: [PDFTextRun]) -> [ImportedTextRun] {
            runs.map { run in
                let textColor = run.attributes.color
                let color = NotebookImportColor(red: textColor.red, green: textColor.green, blue: textColor.blue, alpha: 1)
                return ImportedTextRun(text: run.text, font: .family(run.attributes.fontFamily), sizeInPoints: run.attributes.fontSize, color: color,
                                       isUnderlined: false, link: nil)
            }
        }
        let objects = plan.objects.map { object -> ImportedPageObject in
            guard case .textBox(let textBox) = object, case .rtf = textBox.content else { return object }
            return .textBox(ImportedTextBox(content: .runs(importedRuns(ImportedTextRuns(textBox.content).runs)), origin: textBox.origin,
                                            width: textBox.width, height: textBox.height, rotationRadiansClockwise: textBox.rotationRadiansClockwise,
                                            padding: textBox.padding, fillColor: textBox.fillColor))
        }
        return ImportedReplacementPaper.color(recordedPaperColor: plan.recordedPaperColor, strokes: plan.strokes, objects: objects,
                                              flowingText: importedRuns(flowingText))
    }

    private func plainPage(_ color: NotebookImportColor, size: CGSize, pageIndex: Int) throws -> PDFPage {
        try generatedPage(PaperSpecification(template: .blank, width: size.width, height: size.height,
                                             paperColorHex: Self.hexadecimalText(of: color)), pageIndex: pageIndex)
    }

    /// The source PDF's page, copied when it already has the plan's size, else drawn again at that size.
    private mutating func sourcePaper(numbered pageNumber: Int, of file: ImportedSourceFile, size: CGSize, pageIndex: Int) throws -> Paper {
        let (sourcePage, linkTargets) = try page(numbered: pageNumber, of: file)
        if sourcePage.rotation % 360 == 0, Self.isSameSize(sourcePage.bounds(for: .cropBox).size, size),
           let copiedPage = sourcePage.copy() as? PDFPage {
            return Paper(page: copiedPage, replacesUnreadableBackground: false, linkTargets: linkTargets)
        }
        return Paper(page: try redrawnPage(sourcePage, size: size, pageIndex: pageIndex), replacesUnreadableBackground: false)
    }

    private static func isSameSize(_ firstSize: CGSize, _ secondSize: CGSize) -> Bool {
        abs(firstSize.width - secondSize.width) <= sizeTolerancePoints && abs(firstSize.height - secondSize.height) <= sizeTolerancePoints
    }

    /// Ruled or grid paper of Graphite's paper system, with the source's ruling (`PaperRuling`).
    private static func paper(for ruledPaper: ImportedRuledPaper, size: CGSize) -> PaperSpecification {
        let ruling = PaperRuling(lineColorHex: hexadecimalText(of: ruledPaper.lineColor), lineWidth: ruledPaper.lineWidth,
                                 firstRowFromTop: ruledPaper.firstRowFromTop, leftEdge: ruledPaper.leftEdge, rightEdge: ruledPaper.rightEdge,
                                 gridColumnAnchor: ruledPaper.gridColumnAnchor)
        return PaperSpecification(template: ruledPaper.gridColumnAnchor == nil ? .ruled : .grid, width: size.width, height: size.height,
                                  spacing: ruledPaper.spacing, paperColorHex: hexadecimalText(of: ruledPaper.paperColor), ruling: ruling)
    }

    /// A page Graphite's paper system draws, of exactly the plan's size. Opaque paper: a color's alpha is not used.
    private func generatedPage(_ paper: PaperSpecification, pageIndex: Int) throws -> PDFPage {
        let size = CGSize(width: paper.width, height: paper.height)
        let pageData = try PDFTemplateGenerator.pageData(paper: paper, matching: size)
        // The generator brings a size PDF does not allow into the allowed range; such a page is not the plan's.
        guard let page = PDFDocument(data: pageData)?.page(at: 0), Self.isSameSize(page.bounds(for: .cropBox).size, size) else {
            throw NotebookImportWriterError.unusablePageSize(pageIndex: pageIndex, sizeInPoints: size)
        }
        return page
    }

    private static func hexadecimalText(of color: NotebookImportColor) -> String {
        let components = [color.red, color.green, color.blue].map { component in
            Int((min(max(component.isFinite ? component : 0, 0), 1) * 255).rounded())
        }
        return "#" + components.map { component in String(format: "%02x", component) }.joined()
    }

    private mutating func page(numbered pageNumber: Int, of file: ImportedSourceFile) throws -> (page: PDFPage, linkTargets: PDFLinkTargets) {
        let (document, linkTargets) = try openDocument(file)
        guard pageNumber >= 1, pageNumber <= document.pageCount, let page = document.page(at: pageNumber - 1) else {
            throw NotebookImportWriterError.sourcePageMissing(file, pageNumber: pageNumber, sourcePageCount: document.pageCount)
        }
        return (page, linkTargets)
    }

    /// A document of its own for the file, so the page taken from it shares its annotations with no other page.
    private mutating func openDocument(_ file: ImportedSourceFile) throws -> (document: PDFDocument, linkTargets: PDFLinkTargets) {
        if let openIndex = openSourceDocuments.firstIndex(where: { openDocument in openDocument.file == file }) {
            let reused = openSourceDocuments.remove(at: openIndex)
            openSourceDocuments.append(reused)
            guard let document = PDFDocument(data: reused.contents) else { throw NotebookImportWriterError.sourceFileNotOpenablePDF(file) }
            return (document, reused.linkTargets)
        }
        guard !unreadableFiles.contains(file) else { throw NotebookImportWriterError.sourceFileNotOpenablePDF(file) }
        let contents: Data
        do {
            contents = try sourceFiles.contents(of: file)
        } catch {
            unreadableFiles.insert(file)
            throw NotebookImportWriterError.sourceFileUnreadable(file, underlyingError: error)
        }
        guard let readDocument = PDFDocument(data: contents), !readDocument.isLocked else {
            unreadableFiles.insert(file)
            throw NotebookImportWriterError.sourceFileNotOpenablePDF(file)
        }
        let linkTargets = PDFLinkTargets(in: readDocument)
        let copiedContents = linkTargets.dataWithoutLinks(from: contents) ?? contents
        // Opened again: PDFKit's copy of a page whose annotations were read has a popup more for a note without one.
        guard let document = PDFDocument(data: copiedContents) else { throw NotebookImportWriterError.sourceFileNotOpenablePDF(file) }
        if openSourceDocuments.count >= Self.maximumOpenSourceDocuments { openSourceDocuments.removeFirst() }
        openSourceDocuments.append((file, copiedContents, linkTargets))
        return (document, linkTargets)
    }

    /// The source page as it is shown (its crop box, turned by its rotation), stretched to `size`.
    private func redrawnPage(_ sourcePage: PDFPage, size: CGSize, pageIndex: Int) throws -> PDFPage {
        let shownBounds = sourcePage.bounds(for: .cropBox).applying(sourcePage.transform(for: .cropBox))
        let output = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: size)
        guard shownBounds.width > 0, shownBounds.height > 0, let consumer = CGDataConsumer(data: output),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NotebookImportWriterError.backgroundNotDrawn(pageIndex: pageIndex)
        }
        context.beginPDFPage(nil)
        context.scaleBy(x: size.width / shownBounds.width, y: size.height / shownBounds.height)
        sourcePage.draw(with: .cropBox, to: context)
        context.endPDFPage()
        context.closePDF()
        guard let page = PDFDocument(data: output as Data)?.page(at: 0) else {
            throw NotebookImportWriterError.backgroundNotDrawn(pageIndex: pageIndex)
        }
        return page
    }
}
