/**
 * File: NotePDFRenderer.swift
 * ---------------------------
 * Layer: UI
 * Description: Draws a note into a PDF as its reading view shows it: builds its blocks off the main actor,
 *              measures each at the page's layout width, lays them out on pages with NotePageFlow, and draws them
 *              into a PDF context page by page, their text kept as text; or, for a picture of it, on one page as tall
 *              as the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 31/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore

/// A note to print: its text and where it is, how its vault reads, and how it looks.
struct NotePDFSource {
    let text: String
    let path: VaultPath
    let vault: ReadingVault
    /// The reading view's configuration, whose vault settings (line breaks, colours,
    /// property types) the PDF keeps.
    let readingConfiguration: ReadingConfiguration
    /// The note's name, the PDF's title.
    let title: String
    let appearance: NotePDFAppearance
}

/// A finished PDF of a note.
struct NotePDF: Sendable {
    let data: Data
    let pageCount: Int
}

/// Draws one note into a PDF with one set of options. SwiftUI draws only on the main actor,
/// so measuring and drawing run there, block by block with a turn of the main actor between
/// blocks; building the blocks, reading pictures and finishing the PDF run off it.
@MainActor
final class NotePDFRenderer {
    private let source: NotePDFSource
    private let options: NotePDFOptions
    private var blocks: [NotePDFBlock] = []
    private var measuredSizes: [UnitRun: (height: CGFloat, fittingScale: CGFloat)] = [:]
    private var measuredCutOffsets: [UnitRun: [Double]] = [:]
    /// Blocks drawn until they held their size, kept from measuring to the page they are drawn on: settling one takes three
    /// drawings and more, which each block went through twice. Each is let go of once its last page is drawn.
    private var settledDrawings: [UnitRun: SettledDrawing] = [:]
    /// The most of them held at once; blocks past it settle again where they are drawn.
    private let maximumKeptDrawings: Int
    /// How often a block was drawn until it held its size, which a test counts.
    private(set) var settlingCount = 0
    var keptDrawingCount: Int { settledDrawings.count }
    /// Pages of embedded PDFs, read once per block on the main actor that draws them.
    private var embeddedPages: [Int: PDFPage] = [:]
    /// The height of the pages drawn, in points: the paper's, or the note's for one page as tall as it.
    private var pagePointHeight: CGFloat

    /// A block drawn with a run of its parts.
    private struct UnitRun: Hashable {
        let blockIndex: Int
        let units: Range<Int>
    }

    private typealias SettledDrawing = (renderer: ImageRenderer<NotePDFPrintedBlock>, size: CGSize)

    /// About 35 pages of paragraphs, some 50 MB: a block's drawing takes about 0.2 MB.
    static let defaultMaximumKeptDrawings = 300
    /// Drawings of a block before its size is trusted: Textual parses, styles and lays out
    /// a text in steps that each update its state after a drawing.
    private static let minimumSettlingDrawings = 3
    /// The most drawings a block is given to stop changing size.
    private static let maximumSettlingDrawings = 10
    /// Pixels per point of what SwiftUI cannot draw as vectors into a PDF: formulas, which
    /// Textual draws as canvas symbols. Four keeps them sharp when the page is zoomed in.
    private static let rasterizationScale: CGFloat = 4
    /// Pixels per point of the picture of a block searched for gaps between its lines.
    private static let gapSearchPixelsPerPoint: CGFloat = 2
    /// The tallest picture searched for gaps, in pixels, which keeps its memory bounded: a taller block is drawn in several.
    private static let maximumGapSearchPixelHeight = 8_192

    init(source: NotePDFSource, options: NotePDFOptions, maximumKeptDrawings: Int = NotePDFRenderer.defaultMaximumKeptDrawings) {
        self.source = source
        self.options = options
        self.maximumKeptDrawings = maximumKeptDrawings
        pagePointHeight = options.pagePointSize.height
    }

    /// The note on one page as tall as it, at the paper's width and margins, for a picture of
    /// it: no block is cut or scaled to fit a page.
    func renderOnOnePage(reportProgress: (Double) -> Void) async throws -> NotePDF {
        try await render(pageLimit: nil, isOnOnePage: true, reportProgress: reportProgress)
    }

    /// The note as a PDF. Cancelling the task stops it between blocks and leaves nothing behind.
    /// - Parameters:
    ///   - pageLimit: Stops after this many pages, for a preview; nil prints the whole note.
    ///   - reportProgress: Called with the fraction done, from 0 to 1.
    func render(pageLimit: Int? = nil, reportProgress: (Double) -> Void) async throws -> NotePDF {
        try await render(pageLimit: pageLimit, isOnOnePage: false, reportProgress: reportProgress)
    }

    private func render(pageLimit: Int?, isOnOnePage: Bool, reportProgress: (Double) -> Void) async throws -> NotePDF {
        reportProgress(0)
        let build = try await source.vault.build(source.text, note: source.path, configuration: printingConfiguration)
        try Task.checkCancellation()
        blocks = await NotePDFBlocks.prepared(build.blocks, title: options.includesFileNameAsTitle ? source.title : nil, vault: source.vault, note: source.path,
                                             layoutWidth: options.layoutWidth)
        try Task.checkCancellation()
        let flowBlocks = try await measuredFlowBlocks(pageLimit: pageLimit) { fraction in reportProgress(0.1 + 0.4 * fraction) }
        // One page holds every block with room to spare: their heights and the room between them.
        let pageHeight = isOnOnePage ? Double(await measuredTotalHeight(of: flowBlocks)) + 1 : Double(options.layoutPageHeight)
        let allPlacements = await NotePageFlow.placements(of: flowBlocks, pageHeight: pageHeight, measurements: measurements)
        if isOnOnePage {
            let textHeight = allPlacements.map { placement in placement.top + placement.height }.max() ?? 0
            pagePointHeight = options.pagePointSize.height - options.contentRect.height + CGFloat(textHeight) * options.layoutScale
        }
        let placements = pageLimit.map { limit in allPlacements.filter { placement in placement.pageIndex < limit } } ?? allPlacements
        let drawing = try await draw(placements) { fraction in reportProgress(0.5 + 0.45 * fraction) }
        let data = try await NotePDFFinishing.finished(drawing.data, title: source.title, headings: drawing.headings, linkAreas: drawing.linkAreas)
        reportProgress(1)
        return NotePDF(data: data, pageCount: drawing.pageCount)
    }

    /// The reading view's configuration for paper: Markdown divided into sections so pages
    /// end between them, no plugins (they draw in a web view the PDF cannot hold), and
    /// properties only when asked for.
    private var printingConfiguration: ReadingConfiguration {
        var configuration = source.readingConfiguration
        configuration.usesReadableLineLength = false
        configuration.showsProperties = options.includesProperties
        configuration.inlineTitle = nil
        configuration.textSize = NotePDFOptions.layoutTextSize
        configuration.pluginCodeBlockLanguages = []
        configuration.runsPluginPostProcessors = false
        configuration.marksUnresolvedLinks = false
        configuration.dividesMarkdownIntoSections = true
        return configuration
    }

    // MARK: Measuring

    /// Measures every block, giving the app a turn now and then; for a preview, only the
    /// blocks the first pages can hold.
    private func measuredFlowBlocks(pageLimit: Int?, reportProgress: (Double) -> Void) async throws -> [NotePageFlow.Block] {
        var flowBlocks: [NotePageFlow.Block] = []
        var measuredTotal: CGFloat = 0
        for (blockIndex, block) in blocks.enumerated() {
            if let pageLimit, measuredTotal > CGFloat(pageLimit + 1) * options.layoutPageHeight { break }
            measuredTotal += await height(of: blockIndex, units: 0..<block.unitCount)
            if block.unitCount > 1 { _ = await height(of: blockIndex, units: 0..<1) }
            flowBlocks.append(NotePageFlow.Block(unitCount: block.unitCount, spacingBefore: Self.blockSpacing, keepsWithNext: block.keepsWithNext,
                                                 scalesToFit: block.scalesToFit))
            reportProgress(Double(blockIndex + 1) / Double(blocks.count))
            try Task.checkCancellation()
        }
        return flowBlocks
    }

    /// Every block's whole height and the room before it, in layout points.
    private func measuredTotalHeight(of flowBlocks: [NotePageFlow.Block]) async -> CGFloat {
        var total: CGFloat = 0
        for (blockIndex, block) in flowBlocks.enumerated() {
            total += await height(of: blockIndex, units: 0..<block.unitCount) + CGFloat(block.spacingBefore)
        }
        return total
    }

    /// The reading view's room between blocks.
    private static let blockSpacing: Double = 14

    private var measurements: NotePageFlow.Measurements {
        NotePageFlow.Measurements(height: { [unowned self] blockIndex, units in Double(await height(of: blockIndex, units: units)) },
                                  cutOffsets: { [unowned self] blockIndex, units in await cutOffsets(of: blockIndex, units: units) },
                                  fittingScale: { [unowned self] blockIndex, units in Double(await measuredSize(of: blockIndex, units: units).fittingScale) },
                                  isDivisible: { [unowned self] blockIndex, unit in blocks[blockIndex].isDivisible(atUnit: unit) })
    }

    private func height(of blockIndex: Int, units: Range<Int>) async -> CGFloat {
        await measuredSize(of: blockIndex, units: units).height
    }

    /// The height of the block at the size it is drawn on the page, and how much smaller that is than its own.
    private func measuredSize(of blockIndex: Int, units: Range<Int>) async -> (height: CGFloat, fittingScale: CGFloat) {
        let run = UnitRun(blockIndex: blockIndex, units: units)
        if let size = measuredSizes[run] { return size }
        let size: (height: CGFloat, fittingScale: CGFloat)
        if case .pdfPage = blocks[blockIndex].content {
            let shownSize = embeddedPage(of: blockIndex)?.shownSize ?? CGSize(width: 1, height: 1)
            size = (options.layoutWidth * shownSize.height / max(shownSize.width, 1), 1)
        } else {
            let settledSize = await settledRenderer(of: blockIndex, units: units).size
            let scale = fittingScale(ofWidth: settledSize.width)
            size = (settledSize.height * scale, scale)
        }
        measuredSizes[run] = size
        return size
    }

    /// Where the block can be cut without cutting a line: the gaps found in pictures of it,
    /// at the size it is drawn on the page.
    private func cutOffsets(of blockIndex: Int, units: Range<Int>) async -> [Double] {
        let run = UnitRun(blockIndex: blockIndex, units: units)
        if let offsets = measuredCutOffsets[run] { return offsets }
        let (renderer, blockSize) = await settledRenderer(of: blockIndex, units: units)
        let fittingScale = Double(fittingScale(ofWidth: blockSize.width))
        let offsets = PrintedLineGaps.cutOffsets(inBands: Self.gapSearchPictures(of: renderer), pixelsPerPoint: Double(Self.gapSearchPixelsPerPoint))
            .map { offset in offset * fittingScale }
        measuredCutOffsets[run] = offsets
        return offsets
    }

    /// The block in pictures from its top, each beginning with the last row of the one above it, drawn as the page draws it
    /// (`draw(_:in:)`). The renderer's own picture has its lines at whole pixels of that picture: in a tall block they were
    /// points away from where the page has them, and a cut between two lines went through one.
    private static func gapSearchPictures(of renderer: ImageRenderer<NotePDFPrintedBlock>) -> [CGImage] {
        var pictures: [CGImage] = []
        renderer.render(rasterizationScale: gapSearchPixelsPerPoint) { size, drawView in
            let width = Int((size.width * gapSearchPixelsPerPoint).rounded(.up)), height = Int((size.height * gapSearchPixelsPerPoint).rounded(.up))
            guard width > 0, height > 0 else { return }
            for topRow in stride(from: 0, to: height, by: maximumGapSearchPixelHeight - 1) {
                let bandHeight = min(maximumGapSearchPixelHeight, height - topRow)
                guard let context = CGContext(data: nil, width: width, height: bandHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                // As on a page: the view draws upright from its bottom left, its top at the first picture's.
                context.translateBy(x: 0, y: CGFloat(topRow + bandHeight))
                context.scaleBy(x: gapSearchPixelsPerPoint, y: gapSearchPixelsPerPoint)
                context.translateBy(x: 0, y: -size.height)
                drawView(context)
                guard let picture = context.makeImage() else { return }
                pictures.append(picture)
            }
        }
        return pictures
    }

    /// How much smaller a block is drawn so that it fits the column: 1 for a block as wide as
    /// the column, less for one that cannot narrow to it, as a table of many columns of long
    /// words. Such a block ran past the column's right edge and lost its last columns at the
    /// page's edge, in a PDF and in a section dropped on a notebook page (HUNT-404).
    private func fittingScale(ofWidth width: CGFloat) -> CGFloat {
        width > options.layoutWidth + ColumnWidthFrame.widthTolerance ? options.layoutWidth / width : 1
    }

    /// A renderer of the block whose drawing has stopped changing, as kept or made now.
    private func settledRenderer(of blockIndex: Int, units: Range<Int>) async -> SettledDrawing {
        let run = UnitRun(blockIndex: blockIndex, units: units)
        if let kept = settledDrawings[run] { return kept }
        let settled = await newSettledRenderer(of: blockIndex, units: units)
        if settledDrawings.count < maximumKeptDrawings { settledDrawings[run] = settled }
        return settled
    }

    /// The block drawn again, with a turn of the main actor between drawings for Textual's updates, until its height holds.
    private func newSettledRenderer(of blockIndex: Int, units: Range<Int>) async -> SettledDrawing {
        settlingCount += 1
        let renderer = ImageRenderer(content: NotePDFPrintedBlock(block: blocks[blockIndex], units: units, root: source.vault.root,
                                                                  layoutWidth: options.layoutWidth, appearance: source.appearance,
                                                                  runsFromRightToLeft: source.readingConfiguration.runsFromRightToLeft))
        renderer.proposedSize = ProposedViewSize(width: options.layoutWidth, height: nil)
        var previousSize = CGSize(width: -1, height: -1)
        for drawing in 1...Self.maximumSettlingDrawings {
            var drawnSize = CGSize.zero
            renderer.render { size, _ in drawnSize = size }
            if drawing >= Self.minimumSettlingDrawings, abs(drawnSize.height - previousSize.height) < Self.sliceTolerance,
               abs(drawnSize.width - previousSize.width) < Self.sliceTolerance {
                return (renderer, drawnSize)
            }
            previousSize = drawnSize
            await Task.yield()
        }
        return (renderer, previousSize)
    }

    private func embeddedPage(of blockIndex: Int) -> PDFPage? {
        if let page = embeddedPages[blockIndex] { return page }
        guard case .pdfPage(let printedPage) = blocks[blockIndex].content, let page = printedPage.page() else { return nil }
        embeddedPages[blockIndex] = page
        return page
    }

    // MARK: Drawing

    /// The PDF drawn so far, and where its headings and web links are.
    private struct Drawing {
        let data: Data
        let pageCount: Int
        let headings: [NotePDFFinishing.Heading]
        let linkAreas: [NotePDFFinishing.LinkArea]
    }

    private func draw(_ placements: [NotePageFlow.Placement], reportProgress: (Double) -> Void) async throws -> Drawing {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: CGSize(width: options.pagePointSize.width, height: pagePointHeight))
        let documentInformation = [kCGPDFContextTitle as String: source.title, kCGPDFContextCreator as String: "Graphite"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, documentInformation) else {
            throw NotePDFExportError.drawingUnavailable
        }
        let placementsByPage = Dictionary(grouping: placements) { placement in placement.pageIndex }
        // An empty note still makes a PDF of one empty page.
        let pageCount = max(1, (placements.map(\.pageIndex).max() ?? 0) + 1)
        var headings: [NotePDFFinishing.Heading] = []
        var linkAreas: [NotePDFFinishing.LinkArea] = []
        for pageIndex in 0..<pageCount {
            context.beginPDFPage(nil)
            for placement in placementsByPage[pageIndex] ?? [] {
                await draw(placement, in: context)
                let block = blocks[placement.blockIndex]
                let area = pageRect(of: placement)
                if let heading = block.outlineHeading, placement.units.lowerBound == 0, placement.sliceTop == 0 {
                    headings.append(NotePDFFinishing.Heading(level: heading.level, title: heading.title, pageIndex: pageIndex, top: area.maxY))
                }
                if !block.webLinks.isEmpty {
                    linkAreas.append(NotePDFFinishing.LinkArea(blockIndex: placement.blockIndex, pageIndex: pageIndex, area: area, links: block.webLinks))
                }
            }
            context.endPDFPage()
            // A block that goes on over the page's end is drawn from the same drawing on the next.
            let nextBlockIndex = placementsByPage[pageIndex + 1]?.map(\.blockIndex).min() ?? blocks.count
            settledDrawings = settledDrawings.filter { drawing in drawing.key.blockIndex >= nextBlockIndex }
            reportProgress(Double(pageIndex + 1) / Double(pageCount))
            await Task.yield()
            if Task.isCancelled {
                context.closePDF()
                throw CancellationError()
            }
        }
        context.closePDF()
        return Drawing(data: data as Data, pageCount: pageCount, headings: headings, linkAreas: linkAreas)
    }

    /// The place's rectangle on the page in PDF coordinates, from the page's bottom left.
    private func pageRect(of placement: NotePageFlow.Placement) -> CGRect {
        let contentRect = options.contentRect
        let top = contentRect.minY + placement.top * options.layoutScale
        let height = placement.height * options.layoutScale
        return CGRect(x: contentRect.minX, y: pagePointHeight - top - height, width: contentRect.width, height: height)
    }

    private func draw(_ placement: NotePageFlow.Placement, in context: CGContext) async {
        let area = pageRect(of: placement)
        let scale = options.layoutScale * placement.scale
        if case .pdfPage = blocks[placement.blockIndex].content {
            if let page = embeddedPage(of: placement.blockIndex) { draw(page, width: options.layoutWidth * scale, top: area.maxY, in: context) }
            return
        }
        let settled = await settledRenderer(of: placement.blockIndex, units: placement.units)
        // The band's edges are measured at the size drawn on the page; the view's own are larger
        // for a block drawn smaller to fit the column.
        let fittingScale = fittingScale(ofWidth: settled.size.width)
        let sliceTop = placement.sliceTop / fittingScale, sliceBottom = placement.sliceBottom / fittingScale
        settled.renderer.render(rasterizationScale: Self.rasterizationScale) { size, drawView in
            context.saveGState()
            // The view draws upright with its bottom left at the origin; its band from
            // `sliceTop` down goes to the top of the place on the page.
            context.translateBy(x: area.minX, y: area.maxY)
            context.scaleBy(x: scale * fittingScale, y: scale * fittingScale)
            context.translateBy(x: 0, y: -(size.height - sliceTop))
            let isSlice = sliceTop > Self.sliceTolerance || sliceBottom < size.height - Self.sliceTolerance
            if isSlice {
                context.clip(to: CGRect(x: -size.width, y: size.height - sliceBottom, width: size.width * 3,
                                        height: sliceBottom - sliceTop))
            }
            drawView(context)
            context.restoreGState()
        }
    }

    /// How far, in points, a band may differ from the whole drawing and still be drawn whole:
    /// measured and drawn heights of one view differ by rounding.
    private static let sliceTolerance: CGFloat = 0.5

    /// An embedded PDF's page at `width`, its top at `top`, with its annotations.
    private func draw(_ page: PDFPage, width: CGFloat, top: CGFloat, in context: CGContext) {
        let shownSize = page.shownSize
        guard shownSize.width > 0 else { return }
        let scale = width / shownSize.width
        context.saveGState()
        context.translateBy(x: options.contentRect.minX, y: top - shownSize.height * scale)
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
    }
}
