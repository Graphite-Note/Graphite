/**
 * File: ReadingPicturesAhead.swift
 * --------------------------------
 * Layer: UI
 * Description: The reading view's pictures decoded before a scroll brings them on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// The pictures of a note's reading view in reading order. A row is made only as it comes on screen, and its picture was
/// first asked for then: scrolled through, nearly every photo appeared in a room that had been empty.
@MainActor
final class ReadingPicturesAhead {
    struct Picture: Equatable {
        let blockIdentifier: String
        let location: URL
        let displaySize: EmbedDisplaySize?
        /// How many pictures the phone's grid it is a square of has; nil for a picture on a line of its own.
        var gridPictureCount: Int? = nil
        /// Whether it stands in a line of text, which draws it as wide as the note says or as it is, not as the column.
        var isInsideText = false
    }

    /// How many pictures before and after one shown are decoded ahead, as many as of diagrams (`ReadingDiagramPictures`).
    static let pictureCount = 2

    private var notePictures: [Picture] = []
    /// How wide the note's column is, which the squares of its grids share; nil until it is laid out.
    var columnWidth: CGFloat?

    func showNote(_ blocks: [RenderedBlock]) {
        notePictures = Self.pictures(in: blocks)
    }

    static func pictures(in blocks: [RenderedBlock]) -> [Picture] {
        blocks.flatMap { block -> [Picture] in
            switch block {
            case .image(_, _, let location, let displaySize, _):
                [Picture(blockIdentifier: block.id, location: location, displaySize: displaySize)]
            case .pictureRow(_, let pictures):
                pictures.map { picture in
                    Picture(blockIdentifier: block.id, location: picture.location, displaySize: nil, gridPictureCount: pictures.count)
                }
            case .markdown(_, let text):
                addressesOfPictures(inText: text).map { address in
                    Picture(blockIdentifier: block.id, location: URL(fileURLWithPath: address.path),
                            displaySize: PreviewImageFragment.displaySize(in: address), isInsideText: true)
                }
            case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): pictures(in: body)
            case .properties, .displayMath, .heading, .video, .webVideo, .audio, .pdf, .base, .baseFile, .missingEmbed,
                 .missingSection, .footnotes, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .documentCard: []
            }
        }
    }

    /// The opening of the address of a file in the vault, as the reading view's builder writes it for a picture inside a line.
    private static let fileAddressOpening = "](file:"

    /// Whether a block's text shows pictures inside its lines.
    static func hasPictures(inText text: String) -> Bool { text.contains(fileAddressOpening) }

    /// Found by the address alone, which `GraphiteOpenLink.markdownDestination` keeps free of parentheses: parsing the
    /// Markdown of the whole note would take the main thread's time.
    private static func addressesOfPictures(inText text: String) -> [URL] {
        guard hasPictures(inText: text) else { return [] }
        return text.components(separatedBy: fileAddressOpening).dropFirst().compactMap { rest in
            rest.firstIndex(of: ")").flatMap { end in URL(string: "file:" + rest[..<end]) }
        }
    }

    /// The pictures read just after and just before the one of a block, nearest first.
    func neighbors(ofBlockWithIdentifier identifier: String) -> [Picture] {
        guard let first = notePictures.firstIndex(where: { picture in picture.blockIdentifier == identifier }),
              let last = notePictures.lastIndex(where: { picture in picture.blockIdentifier == identifier }) else { return [] }
        return (1...Self.pictureCount).flatMap { distance in [last + distance, first - distance] }
            .filter(notePictures.indices.contains).map { neighbor in notePictures[neighbor] }
    }

    /// Decodes the neighbors for the width they will be shown at, until the task is cancelled. One whose shape is not known
    /// is not on the device, or no picture: it is not downloaded before it is scrolled to.
    func decodeNeighbors(ofBlockWithIdentifier identifier: String, displayScale: CGFloat, zoomScale: Double = 1,
                         pixelWidth: (EmbedDisplaySize?) -> Int?) async {
        for picture in neighbors(ofBlockWithIdentifier: identifier) where ReadingPictureShapes.shared.aspectRatio(of: picture.location) != nil {
            guard !Task.isCancelled else { return }
            if let gridPictureCount = picture.gridPictureCount {
                guard let columnWidth else { continue }
                let width = PictureGridLayout.tilePixelWidth(count: gridPictureCount, width: columnWidth, displayScale: displayScale)
                _ = try? await ReadingImageCache.shared.thumbnail(for: picture.location, kind: .tile, displayPixelWidth: width) // Its tile tells.
            } else if picture.isInsideText {
                // As `VaultImageLoader` asks for it.
                let width = EmbeddedImageDisplayWidth.pixelWidth(columnWidth: nil, displaySize: picture.displaySize?.scaled(by: zoomScale),
                                                                 displayScale: displayScale)
                _ = try? await ReadingImageCache.shared.thumbnail(for: picture.location, kind: .inline, displayPixelWidth: width) // Its text tells.
            } else {
                let width = pixelWidth(picture.displaySize)
                _ = try? await ReadingImageCache.shared.thumbnail(for: picture.location, kind: .block, displayPixelWidth: width) // Its block tells.
            }
        }
    }
}

/// Decodes the pictures before and after a block of several, as a picture on a line of its own does for those around it.
struct ReadingPicturesAheadOfBlock: ViewModifier {
    let blockIdentifier: String
    @Environment(\.readingPicturesAhead) private var picturesAhead
    @Environment(\.embeddedImageColumnWidth) private var columnWidth
    @Environment(\.embeddedImageZoomScale) private var zoomScale
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content.task(id: blockIdentifier) {
            await picturesAhead?.decodeNeighbors(ofBlockWithIdentifier: blockIdentifier, displayScale: displayScale, zoomScale: zoomScale) { displaySize in
                EmbeddedImageDisplayWidth.pixelWidth(columnWidth: columnWidth, displaySize: displaySize?.scaled(by: zoomScale), displayScale: displayScale)
            }
        }
    }
}

extension EnvironmentValues {
    /// The pictures of the note's reading view, decoded ahead of a scroll; nil elsewhere.
    @Entry var readingPicturesAhead: ReadingPicturesAhead? = nil
}

/// The same for a block of text with pictures inside its lines.
struct ReadingPicturesAheadOfText: ViewModifier {
    let blockIdentifier: String
    let text: String

    func body(content: Content) -> some View {
        content.background {
            if ReadingPicturesAhead.hasPictures(inText: text) {
                Color.clear.modifier(ReadingPicturesAheadOfBlock(blockIdentifier: blockIdentifier))
            }
        }
    }
}
