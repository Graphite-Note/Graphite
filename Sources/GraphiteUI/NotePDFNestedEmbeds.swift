/**
 * File: NotePDFNestedEmbeds.swift
 * -------------------------------
 * Layer: UI
 * Description: The pictures, PDF pages, videos and recordings inside a printed note's callouts and embedded notes, read
 *              before drawing: the reading view's own views load a picture while they are shown, and draw a PDF or a
 *              player with a platform view, which a page cannot hold.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The files embedded inside a printed block's callouts and embedded notes, decoded; one missing prints as its name.
struct PrintedNestedEmbeds: Sendable {
    /// A picture, a page of a PDF (its zero-based index), or the part of the page a link names (`PDFLinkPlace.fragment`).
    struct Key: Hashable, Sendable {
        let location: URL
        var pageIndex: Int?
        var partFragment: String?
    }

    var pictures: [Key: ReadingThumbnail] = [:]
    /// The size of each part of a page, at the scale its page would have; whole pages fill the column.
    var partSizes: [Key: EmbedDisplaySize] = [:]

    /// The widest a PDF's page is drawn, in pixels: twice the column of a page.
    private static let maximumPageDimension: CGFloat = 1600

    /// What the callouts and embedded notes of `block` show, at any depth.
    static func inside(_ block: RenderedBlock, layoutWidth: CGFloat) async -> PrintedNestedEmbeds {
        var embeds = PrintedNestedEmbeds()
        for key in keys(inside: block) where embeds.pictures[key] == nil {
            guard !Task.isCancelled else { return embeds }
            if let place = key.partFragment.flatMap(PDFLinkPlace.init(fragment:)),
               let part = await NotePDFBlocks.printedPart(at: place, inFileAt: key.location, layoutWidth: layoutWidth) {
                embeds.pictures[key] = part.picture
                embeds.partSizes[key] = part.displaySize
            } else if let pageIndex = key.pageIndex {
                embeds.pictures[key] = await picture(ofPage: pageIndex, of: key.location)
            } else {
                embeds.pictures[key] = try? await ReadingImageCache.shared.thumbnail(for: key.location, kind: .block) // Unreadable: printed as its name.
            }
        }
        return embeds
    }

    static func key(forPDFAt location: URL, options: PDFEmbedOptions) -> Key {
        Key(location: location, pageIndex: max(0, (options.startPageNumber ?? 1) - 1),
            partFragment: options.place.flatMap { place in place.isArea ? place.fragment : nil })
    }

    private static func keys(inside block: RenderedBlock) -> [Key] {
        switch block {
        case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): body.flatMap { inner in keys(of: inner) }
        case .image, .pdf, .video, .webVideo, .audio, .properties, .markdown, .displayMath, .heading, .base, .baseFile, .missingEmbed, .missingSection,
             .footnotes, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .pictureRow, .documentCard: []
        }
    }

    private static func keys(of block: RenderedBlock) -> [Key] {
        if case .image(_, _, let location, _, _) = block { return [Key(location: location)] }
        if case .pdf(_, _, let location, let options) = block { return [key(forPDFAt: location, options: options)] }
        return keys(inside: block)
    }

    /// A whole page as it is on paper or a slide; nil when the PDF cannot be read, or has no such page.
    static func picture(ofPage pageIndex: Int, of location: URL) async -> ReadingThumbnail? {
        await Task.detached(priority: .userInitiated) { () -> ReadingThumbnail? in
            guard let fileData = try? Data(contentsOf: location, options: .mappedIfSafe), // Unreadable: printed as its name.
                  let page = PrintedPDFPage(fileData: fileData, pageIndex: pageIndex).page() else { return nil }
            let size = page.shownSize
            guard size.width > 0, size.height > 0 else { return nil }
            let scale = min(maximumPageDimension / size.width, 2 * maximumPageDimension / size.height)
            let width = max(1, Int(size.width * scale)), height = max(1, Int(size.height * scale))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .cropBox, to: context)
            return context.makeImage().map { image in
                ReadingThumbnail(image: image, aspectRatio: size.width / size.height, isEditableDrawing: false)
            }
        }.value
    }
}

extension EnvironmentValues {
    /// The embeds inside a printed block's callouts and embedded notes; nil on screen, where each loads itself.
    @Entry var printedNestedEmbeds: PrintedNestedEmbeds? = nil
}

/// An embedded file in a block's text: `screen` on screen; on paper its picture read beforehand, or its name.
struct ScreenOrPaperEmbed<Screen: View>: View {
    let block: RenderedBlock
    @ViewBuilder let screen: Screen
    @Environment(\.printedNestedEmbeds) private var printedEmbeds

    var body: some View {
        if let printedEmbeds { onPaper(printedEmbeds) } else { screen }
    }

    @ViewBuilder private func onPaper(_ embeds: PrintedNestedEmbeds) -> some View {
        switch block {
        case .image(_, let path, let location, let displaySize, _):
            picture(embeds.pictures[PrintedNestedEmbeds.Key(location: location)], displaySize: displaySize, name: path.name, systemImage: "photo")
        case .pdf(_, let path, let location, let options):
            let key = PrintedNestedEmbeds.key(forPDFAt: location, options: options)
            picture(embeds.pictures[key], displaySize: embeds.partSizes[key], name: path.name, systemImage: "doc.richtext")
        case .video(_, let location): name(location.lastPathComponent, systemImage: "film")
        case .audio(_, _, let recordingName): name(recordingName, systemImage: "waveform")
        case .webVideo(_, let video, let writtenTitle):
            name(writtenTitle.flatMap { title in title.isEmpty ? nil : title } ?? video.address.absoluteString, systemImage: "play.rectangle")
        case .callout, .transclusion, .properties, .markdown, .displayMath, .heading, .base, .baseFile, .missingEmbed, .missingSection,
             .footnotes, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .pictureRow, .documentCard: screen
        }
    }

    @ViewBuilder private func picture(_ thumbnail: ReadingThumbnail?, displaySize: EmbedDisplaySize?, name: String, systemImage: String) -> some View {
        if let thumbnail {
            EmbeddedImageView(image: thumbnail.image, aspectRatio: thumbnail.aspectRatio,
                              displayWidth: displaySize.map { size in CGFloat(size.fittedWidth(aspectRatio: thumbnail.aspectRatio)) }, edit: nil, view: nil)
        } else {
            self.name(name, systemImage: systemImage)
        }
    }

    private func name(_ name: String, systemImage: String) -> some View {
        Label(name, systemImage: systemImage)
            .font(.system(size: NotePDFOptions.layoutTextSize * 0.9))
            .foregroundStyle(.secondary)
    }
}
