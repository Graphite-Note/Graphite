/**
 * File: PDFEmbed.swift
 * --------------------
 * Layer: UI
 * Description: A PDF embedded in a note: the viewer of its pages, or, for a link to a highlight or a rectangle, a picture
 *              of that part of the page, which opens the PDF there. A part seen before has its room before it is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import GraphiteApple
import GraphiteCore
import SwiftUI

extension EnvironmentValues {
    /// How often the files a note embeds changed, for the embeds of its reading view that
    /// read their file themselves.
    @Entry var embeddedFileChangeCounts = EmbeddedFileChangeCounts()
    /// Changes with what the vault cannot tell by name (`WorkspaceModel.drawingVersion`), where notes are read.
    @Entry var embeddedFilesDrawingVersion = 0
    /// The workspace's own record of changed files, for how often Graphite saved a PDF.
    @Entry var embeddedFileChanges: EmbeddedFileChanges?
}

extension View {
    /// Tells the embeds of a note that is read which files changed since: its blocks are not built again for them.
    func followingEmbeddedFiles(of configuration: ReadingConfiguration) -> some View {
        environment(\.embeddedFileChangeCounts, configuration.embeddedFileChangeCounts)
            .environment(\.embeddedFilesDrawingVersion, configuration.drawingVersion)
    }
}

/// `![[Paper.pdf]]` and `![[Paper.pdf#page=3&rect=…]]` in the reading view and Live Preview.
struct PDFEmbed: View {
    let path: VaultPath
    let location: URL
    let options: PDFEmbedOptions
    /// Changes when the file does; 0 where notes are read, which say so in the environment (`shownFileVersion`).
    let fileVersion: Int
    /// Opens the PDF in its own tab at a zero-based page index.
    let openInPane: (_ pageIndex: Int) -> Void
    /// Follows a Markdown link to the PDF, given with its part after `#`.
    let follow: (_ target: String) -> Void

    /// The pictures drawn last, kept for every embed while notes are scrolled and rebuilt.
    private static let pictures = PDFRegionPictures()
    private static let shapes = PDFRegionShapes()

    @Environment(\.embeddedFileChangeCounts) private var embeddedFileChangeCounts
    @Environment(\.embeddedFilesDrawingVersion) private var embeddedFilesDrawingVersion
    @Environment(\.embeddedFileChanges) private var embeddedFileChanges
    @Environment(\.readingIsPrinted) private var isPrinted
    @State private var picture: PDFRegionPicture?
    @State private var isPictureUnavailable = false

    var body: some View {
        Group {
            if let area, !isPictureUnavailable {
                regionPicture(of: area)
                    .preference(key: LivePreviewEmbedLoadingKey.self, value: picture == nil)
                    .tellsNoteWhileUndrawn(picture == nil)
            } else if isPrinted {
                PDFPageOnSlide(location: location, pageNumber: options.startPageNumber ?? 1, height: options.height.map { height in CGFloat(height) })
            } else {
                EmbeddedPDFViewer(location: location, startPageNumber: options.startPageNumber, height: options.height.map { height in CGFloat(height) },
                                  drawingVersion: shownFileVersion, openInPane: openInPane)
            }
        }
        // Runs beside the viewer too: a place that was gone may be on the page again.
        .task(id: PictureRequest(location: location, area: area, fileVersion: pictureVersion)) {
            guard let area else { return }
            let drawnPicture = await Self.pictures.picture(of: area, inFileAt: location)
            guard !Task.isCancelled else { return }
            // Fades in the first time this part is drawn; one drawn before, or drawn again as its file changes, does not.
            let isFirstDrawing = !isPrinted && Self.shapes.shape(of: area, inFileAt: location) == nil
            if let drawnPicture {
                Self.shapes.remember(drawnPicture, of: area, inFileAt: location)
            }
            withAnimation(isFirstDrawing && !GraphiteMotion.isReduced ? GraphiteMotion.spring(for: .control) : nil) { picture = drawnPicture }
            isPictureUnavailable = drawnPicture == nil
        }
    }

    /// The part of a page the link names, if it names one.
    private var area: PDFLinkPlace? { options.place.flatMap { place in place.isArea ? place : nil } }

    /// Changes with the file, as other apps change it. In the reading view it never did, and a PDF embedded there stayed as
    /// it was when the note opened.
    private var shownFileVersion: Int { fileVersion + embeddedFilesDrawingVersion + embeddedFileChangeCounts.changeCount(of: path) }

    /// Changes with the file: another app's changes and, for a part of a page, Graphite's own saves.
    private var pictureVersion: Int {
        guard area != nil else { return 0 }
        return shownFileVersion + (embeddedFileChanges?.saveCount(of: path) ?? 0)
    }

    private struct PictureRequest: Equatable {
        let location: URL
        let area: PDFLinkPlace?
        let fileVersion: Int
    }

    private static let placeholderHeight: CGFloat = 60
    private static let cornerRadius = GraphiteChrome.blockCornerRadius

    @ViewBuilder private func regionPicture(of place: PDFLinkPlace) -> some View {
        // The size it is drawn at, or was when it was last seen: a lazy stack makes this view again as it scrolls back.
        let shape = picture.map { picture in PDFRegionShape(partSize: picture.size, pageWidth: picture.shownPageWidth) }
            ?? Self.shapes.shape(of: place, inFileAt: location)
        if let shape {
            Button { follow(WikiLinkResolver.markdownTarget(for: path, fragment: place.fragment)) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    PDFRegionPictureLayout(partSize: shape.partSize, pageWidth: shape.pageWidth) {
                        ZStack {
                            if let picture {
                                Image(decorative: picture.image, scale: 1).resizable()
                            } else {
                                Rectangle().fill(.quaternary.opacity(0.4)).overlay { ProgressView() }.appearsAfterDelay()
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.separator))
                    Label(caption(of: place), systemImage: "doc.richtext")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(path.name) here")
            .accessibilityLabel((picture?.text).flatMap { text in text.isEmpty ? nil : "\(text), \(caption(of: place))" } ?? caption(of: place))
            .accessibilityHint("Opens the PDF at this place")
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: Self.placeholderHeight)
        }
    }

    private func caption(of place: PDFLinkPlace) -> String { "\(path.stem), p.\(place.pageNumber)" }
}

/// The page of an embedded PDF on a slide, whole and without the viewer's bar, as a picture is shown there: the viewer is as
/// tall as an upright page at the slide's width, so the slide showed the page in parts.
private struct PDFPageOnSlide: View {
    let location: URL
    let pageNumber: Int
    /// The height the note gives the viewer, which the page is no higher than.
    let height: CGFloat?
    @Environment(\.embeddedImageMaximumHeight) private var maximumHeight
    @State private var picture: ReadingThumbnail?
    @State private var isUnreadable = false

    private struct Page: Equatable {
        let location: URL
        let number: Int
    }

    private func width(of picture: ReadingThumbnail) -> CGFloat? {
        EmbeddedImageDisplayWidth.width(ofAspectRatio: picture.aspectRatio, displaySize: nil,
                                        maximumHeight: [height, maximumHeight].compactMap { height in height }.min())
    }

    var body: some View {
        Group {
            if let picture {
                EmbeddedImageView(image: picture.image, aspectRatio: picture.aspectRatio, displayWidth: width(of: picture), edit: nil, view: nil)
            } else if isUnreadable {
                Label(location.lastPathComponent, systemImage: "doc.richtext").foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: Page(location: location, number: pageNumber)) {
            let drawnPicture = await PrintedNestedEmbeds.picture(ofPage: max(0, pageNumber - 1), of: location)
            guard !Task.isCancelled else { return }
            picture = drawnPicture
            isUnreadable = drawnPicture == nil
        }
    }
}

/// The size of a drawn part of a page and of its page, in points.
struct PDFRegionShape: Equatable {
    let partSize: CGSize
    let pageWidth: CGFloat
}

/// The sizes of the parts drawn, by file and place, asked as an embed is laid out.
@MainActor
final class PDFRegionShapes {
    private static let rememberedPartCount = 500

    private final class Entry {
        let shape: PDFRegionShape
        init(_ shape: PDFRegionShape) { self.shape = shape }
    }

    private let entries = NSCache<NSString, Entry>()

    init() { entries.countLimit = Self.rememberedPartCount }

    func shape(of place: PDFLinkPlace, inFileAt location: URL) -> PDFRegionShape? {
        entries.object(forKey: Self.key(place, location))?.shape
    }

    func remember(_ picture: PDFRegionPicture, of place: PDFLinkPlace, inFileAt location: URL) {
        entries.setObject(Entry(PDFRegionShape(partSize: picture.size, pageWidth: picture.shownPageWidth)), forKey: Self.key(place, location))
    }

    private static func key(_ place: PDFLinkPlace, _ location: URL) -> NSString { "\(location.path)#\(place.fragment)" as NSString }
}

/// Gives the picture of a part of a page the size it has with its whole page at the column's
/// width, and at least its own size, so its text can be read on a phone; never wider than the
/// column.
struct PDFRegionPictureLayout: Layout {
    let partSize: CGSize
    let pageWidth: CGFloat

    func shownSize(columnWidth: CGFloat) -> CGSize {
        guard partSize.width > 0, pageWidth > 0 else { return .zero }
        let scale = min(columnWidth / partSize.width, max(columnWidth / pageWidth, 1))
        return CGSize(width: partSize.width * scale, height: partSize.height * scale)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let columnWidth = proposal.width, columnWidth.isFinite else { return partSize }
        return shownSize(columnWidth: max(columnWidth, 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}
