/**
 * File: NotePDFBlock.swift
 * ------------------------
 * Layer: UI
 * Description: A note's reading-view blocks as a PDF prints them: callouts printed open, lists, tables, code,
 *              callouts and embedded notes divided into the parts a page may end between, pictures and PDF pages
 *              loaded before drawing, bases run before drawing (also inside callouts and embedded notes), and the headings and
 *              web links the finished PDF needs.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore

/// A web link in a printed block's text: the words it is written on, and where it goes.
struct NotePDFWebLink: Equatable, Sendable {
    /// How many letters and digits before and after a link tell it from others: about four words.
    static let neighbourCount = 24

    let text: String
    let destination: URL
    /// The last letters and digits before the link and the first after it in its text, as UTF-16 units, by which it is
    /// found on the page (`NotePDFLinkMatching`).
    let lettersBefore: [UInt16]
    let lettersAfter: [UInt16]
}

/// One block of a note as it is printed: what draws it, and the parts a page may end between.
struct NotePDFBlock: Sendable {
    enum Content: Sendable {
        /// The note's name above its text.
        case title(String)
        /// A reading-view block drawn whole by the reading view's own views.
        case reading(RenderedBlock)
        /// A list, table or code block, drawn by runs of its items, rows or lines.
        case section(MarkdownSectionUnits)
        /// A callout, drawn by runs of its blocks, each run under the callout's title.
        case callout(type: String, title: String, body: [RenderedBlock])
        /// An embedded note, drawn by runs of its blocks.
        case transclusion(path: VaultPath, heading: String?, body: [RenderedBlock])
        case footnotes([RenderedFootnote])
        /// An image or drawing on a line of its own, decoded before drawing.
        case picture(ReadingThumbnail, displaySize: EmbedDisplaySize?)
        /// A page of an embedded PDF, drawn as the PDF draws it, its text kept as text.
        case pdfPage(PrintedPDFPage)
        /// A base's cards, list or table, drawn by runs of its rows (`NotePDFBase`).
        case base(PrintedBase)
        /// An embed the paper cannot show, such as a video, printed as its file's name.
        case fileName(String, systemImage: String)
    }

    let content: Content
    /// The heading's level and text, for the PDF's outline; nil for other blocks.
    var outlineHeading: (level: Int, title: String)?
    var webLinks: [NotePDFWebLink] = []
    /// The bases inside its callouts and embedded notes, run before drawing.
    var nestedBases: [PrintedBaseKey: PrintedBase] = [:]
    /// The pictures and PDF pages inside its callouts and embedded notes, read before drawing.
    var nestedEmbeds = PrintedNestedEmbeds()

    /// Parts a page may end between; 1 for a block printed whole.
    var unitCount: Int {
        switch content {
        case .section(let units): units.unitCount
        case .callout(_, _, let body), .transclusion(_, _, let body): max(1, body.count)
        case .footnotes(let notes): max(1, notes.count)
        case .base(let base): base.unitCount
        case .title, .reading, .picture, .pdfPage, .fileName: 1
        }
    }

    /// Whether the part at `unit` is a list, table or code block in a callout or an embedded note, which outside of one would
    /// be printed by runs of its items (`MarkdownSectionUnits`), or a list item with items nested in it.
    func isDivisible(atUnit unit: Int) -> Bool {
        if case .section(let units) = content { return units.holdsNestedItems(atUnit: unit) }
        let body: [RenderedBlock] = switch content {
        case .callout(_, _, let body), .transclusion(_, _, let body), .reading(.callout(_, _, _, _, let body)): body
        case .title, .reading, .section, .footnotes, .picture, .pdfPage, .base, .fileName: []
        }
        guard body.indices.contains(unit), case .markdown(_, let text) = body[unit] else { return false }
        return MarkdownSectionUnits.units(of: text) != nil
    }

    /// A heading or the title, which a page never ends with.
    var keepsWithNext: Bool {
        switch content {
        case .title: true
        case .reading(let block): if case .heading = block { true } else { false }
        case .section, .callout, .transclusion, .footnotes, .picture, .pdfPage, .base, .fileName: false
        }
    }

    /// A picture or PDF page, scaled down to fit a page rather than cut.
    var scalesToFit: Bool {
        switch content {
        case .picture, .pdfPage: true
        case .title, .reading, .section, .callout, .transclusion, .footnotes, .base, .fileName: false
        }
    }
}

/// A page of a PDF embedded in a note: the file's bytes, read off the main thread, and the
/// page's zero-based index.
struct PrintedPDFPage: Sendable {
    let fileData: Data
    let pageIndex: Int

    /// The page, read from the bytes, with its annotations; nil when the file is not a PDF,
    /// has no such page, or needs a password, without which PDFKit gives an empty sheet. Each call reads a new document, which stays on the thread that
    /// asked for it.
    func page() -> PDFPage? {
        guard let document = PDFDocument(data: fileData), !document.isLocked else { return nil }
        return document.page(at: pageIndex)
    }
}

extension PDFPage {
    /// The page's crop box as the page is shown, turned by its rotation.
    var shownSize: CGSize {
        let box = bounds(for: .cropBox).size
        return rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }
}

/// Turns a note's reading-view blocks into printed blocks, loading what drawing them needs.
enum NotePDFBlocks {
    /// The printed blocks of a note: its title when asked for, then its blocks, with callouts
    /// opened, pictures and embedded PDF pages read, bases run, and inline images loaded into
    /// the reading view's image cache, so each block draws completely the first time.
    /// - Parameters:
    ///   - note: The printed note, `this` in its bases.
    ///   - layoutWidth: The page's layout width, which sets how many cards a row of a base holds.
    static func prepared(_ blocks: [RenderedBlock], title: String?, vault: ReadingVault, note: VaultPath, layoutWidth: CGFloat) async -> [NotePDFBlock] {
        let root = vault.root
        var printed: [NotePDFBlock] = title.map { title in [NotePDFBlock(content: .title(title))] } ?? []
        for block in openedForPrinting(blocks) {
            guard !Task.isCancelled else { return printed }
            var printedBlock = await printedBlock(for: block, vault: vault, note: note, layoutWidth: layoutWidth)
            let scan = await NotePDFTextScan.scanning(markdownTexts(in: block), root: root)
            await scan.loadInlineImages()
            printedBlock.webLinks = scan.webLinks
            printedBlock.nestedBases = await NotePDFBases.nested(in: block, note: note, vault: vault, layoutWidth: layoutWidth)
            printedBlock.nestedEmbeds = await PrintedNestedEmbeds.inside(block, layoutWidth: layoutWidth)
            if case .heading(_, let level, let text, _) = block {
                printedBlock.outlineHeading = (level, await NotePDFTextScan.plainText(of: text, root: root))
            }
            printed.append(printedBlock)
        }
        return printed
    }

    /// The part of a page an embedded link names, such as a highlight, at the scale its page would have. It is a
    /// picture, as on screen: a page drawn cut to the part would keep the text of the whole page in the note's PDF,
    /// hidden but there for whoever gets it. Nil for a link to a page, or a place that is not there any more.
    static func printedPart(at place: PDFLinkPlace, inFileAt location: URL, layoutWidth: CGFloat) async
        -> (picture: ReadingThumbnail, displaySize: EmbedDisplaySize)? {
        guard place.isArea, let part = await PDFRegionPictures().picture(of: place, inFileAt: location) else { return nil }
        let thumbnail = ReadingThumbnail(image: part.image, aspectRatio: part.size.width / part.size.height, isEditableDrawing: false)
        let width = Double(part.size.width * layoutWidth / part.shownPageWidth)
        return (thumbnail, EmbedDisplaySize(width: width, height: nil))
    }

    /// The embedded page of a PDF, or the part of it the link names; one that cannot be read prints as its name.
    private static func printedPDF(at location: URL, named name: String, options: PDFEmbedOptions, layoutWidth: CGFloat) async -> NotePDFBlock {
        if let place = options.place, let part = await printedPart(at: place, inFileAt: location, layoutWidth: layoutWidth) {
            return NotePDFBlock(content: .picture(part.picture, displaySize: part.displaySize))
        }
        guard let fileData = try? await readFile(at: location) else { // Unreadable: printed as its name.
            return NotePDFBlock(content: .fileName(name, systemImage: "doc.richtext"))
        }
        let page = PrintedPDFPage(fileData: fileData, pageIndex: max(0, (options.startPageNumber ?? 1) - 1))
        guard page.page() != nil else { return NotePDFBlock(content: .fileName(name, systemImage: "doc.richtext")) }
        return NotePDFBlock(content: .pdfPage(page))
    }

    private static func printedBlock(for block: RenderedBlock, vault: ReadingVault, note: VaultPath, layoutWidth: CGFloat) async -> NotePDFBlock {
        switch block {
        case .markdown(_, let text), .pluginSection(_, let text, _):
            if let units = MarkdownSectionUnits.units(of: text) { return NotePDFBlock(content: .section(units)) }
            return NotePDFBlock(content: .reading(.markdown(id: 0, text: text)))
        case .callout(_, let type, let title, _, let body) where body.count > 1:
            return NotePDFBlock(content: .callout(type: type, title: title, body: body))
        case .transclusion(_, let path, let heading, let body):
            return NotePDFBlock(content: .transclusion(path: path, heading: heading, body: body))
        case .footnotes(_, let notes) where notes.count > 1:
            return NotePDFBlock(content: .footnotes(notes))
        case .image(_, let path, let location, let displaySize, _):
            guard let thumbnail = try? await ReadingImageCache.shared.thumbnail(for: location, kind: .block) else { // Unreadable: printed as its name.
                return NotePDFBlock(content: .fileName(path.name, systemImage: "photo"))
            }
            return NotePDFBlock(content: .picture(thumbnail, displaySize: displaySize))
        case .pdf(_, let path, let location, let options):
            return await printedPDF(at: location, named: path.name, options: options, layoutWidth: layoutWidth)
        case .video(_, let location):
            return NotePDFBlock(content: .fileName(location.lastPathComponent, systemImage: "film"))
        case .audio(_, _, let name):
            return NotePDFBlock(content: .fileName(name, systemImage: "waveform"))
        case .webVideo(_, let video, let writtenTitle):
            return NotePDFBlock(content: .fileName(writtenTitle.flatMap { title in title.isEmpty ? nil : title } ?? video.address.absoluteString,
                                                   systemImage: "play.rectangle"))
        case .baseFile(_, let path, let viewName):
            return await printedBase(.file(path), viewName: viewName, name: path.name, vault: vault, note: note, layoutWidth: layoutWidth)
        case .base(_, let yaml):
            return await printedBase(.inline(yaml), viewName: nil, name: "Base", vault: vault, note: note, layoutWidth: layoutWidth)
        // A PDF is exported without the phone's picture grids and document cards (`ReadingConfiguration.usesPhoneEmbeds`).
        case .properties, .displayMath, .heading, .callout, .missingEmbed, .missingSection, .footnotes, .pluginCodeBlock, .diagram, .webFrame,
             .pictureRow, .documentCard:
            return NotePDFBlock(content: .reading(block))
        }
    }

    /// A base drawn as the reading view shows it; a map, a kanban, or a base that cannot run
    /// here prints as its name.
    private static func printedBase(_ source: BaseSource, viewName: String?, name: String, vault: ReadingVault, note: VaultPath,
                                    layoutWidth: CGFloat) async -> NotePDFBlock {
        guard let base = await NotePDFBases.printed(source, viewName: viewName, note: note, vault: vault, layoutWidth: layoutWidth) else {
            return NotePDFBlock(content: .fileName(name, systemImage: "tablecells"))
        }
        return NotePDFBlock(content: .base(base))
    }

    /// Reads a file off the main thread.
    private static func readFile(at location: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try Data(contentsOf: location, options: .mappedIfSafe) }.value
    }

    /// The blocks with every callout open and without its fold button, as Obsidian prints a
    /// folded callout.
    static func openedForPrinting(_ blocks: [RenderedBlock]) -> [RenderedBlock] {
        blocks.map { block in
            switch block {
            case .callout(let id, let type, let title, _, let body):
                .callout(id: id, type: type, title: title, folding: .notFoldable, body: openedForPrinting(body))
            case .transclusion(let id, let path, let heading, let body):
                .transclusion(id: id, path: path, heading: heading, body: openedForPrinting(body))
            case .properties, .markdown, .displayMath, .heading, .video, .audio, .pdf, .base, .baseFile, .missingEmbed, .missingSection, .image,
                 .footnotes, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .webVideo, .pictureRow, .documentCard:
                block
            }
        }
    }

    /// The Markdown a block draws, with that of the blocks inside it.
    static func markdownTexts(in block: RenderedBlock) -> [String] {
        switch block {
        case .markdown(_, let text), .displayMath(_, let text), .heading(_, _, let text, _), .pluginSection(_, let text, _): [text]
        case .callout(_, _, let title, _, let body): [title] + body.flatMap(markdownTexts(in:))
        case .transclusion(_, _, _, let body): body.flatMap(markdownTexts(in:))
        case .footnotes(_, let notes): notes.map(\.text)
        // A frame's page cannot be printed: its box shows the address, which the finished PDF links to the page.
        case .webFrame(_, let frame): ["<" + frame.address.absoluteString + ">"]
        // A video card prints as its title, with the address the finished PDF links to the video.
        case .webVideo(_, let video, _): ["<" + video.address.absoluteString + ">"]
        case .properties, .video, .audio, .pdf, .base, .baseFile, .missingEmbed, .missingSection, .image, .pluginCodeBlock, .diagram, .pictureRow,
             .documentCard: []
        }
    }
}
