/**
 * File: ReadingPicturesAhead.swift
 * --------------------------------
 * Layer: UI
 * Description: The reading view's pictures decoded before a scroll brings them on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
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
    }

    /// How many pictures before and after one shown are decoded ahead, as many as of diagrams (`ReadingDiagramPictures`).
    static let pictureCount = 2

    private var notePictures: [Picture] = []

    func showNote(_ blocks: [RenderedBlock]) {
        notePictures = Self.pictures(in: blocks)
    }

    static func pictures(in blocks: [RenderedBlock]) -> [Picture] {
        blocks.flatMap { block -> [Picture] in
            switch block {
            case .image(_, _, let location, let displaySize, _):
                [Picture(blockIdentifier: block.id, location: location, displaySize: displaySize)]
            case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): pictures(in: body)
            case .properties, .markdown, .displayMath, .heading, .video, .webVideo, .audio, .pdf, .base, .baseFile, .missingEmbed,
                 .missingSection, .footnotes, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .pictureRow, .documentCard: []
            }
        }
    }

    /// The pictures read just after and just before the one of a block, nearest first.
    func neighbors(ofBlockWithIdentifier identifier: String) -> [Picture] {
        guard let index = notePictures.firstIndex(where: { picture in picture.blockIdentifier == identifier }) else { return [] }
        return (1...Self.pictureCount).flatMap { distance in [index + distance, index - distance] }
            .filter(notePictures.indices.contains).map { neighbor in notePictures[neighbor] }
    }

    /// Decodes the neighbors for the width they will be shown at, until the task is cancelled. One whose shape is not known
    /// is not on the device, or no picture: it is not downloaded before it is scrolled to.
    func decodeNeighbors(ofBlockWithIdentifier identifier: String, pixelWidth: (EmbedDisplaySize?) -> Int?) async {
        for picture in neighbors(ofBlockWithIdentifier: identifier) where ReadingPictureShapes.shared.aspectRatio(of: picture.location) != nil {
            guard !Task.isCancelled else { return }
            let width = pixelWidth(picture.displaySize)
            _ = try? await ReadingImageCache.shared.thumbnail(for: picture.location, kind: .block, displayPixelWidth: width) // Its block tells.
        }
    }
}

extension EnvironmentValues {
    /// The pictures of the note's reading view, decoded ahead of a scroll; nil elsewhere.
    @Entry var readingPicturesAhead: ReadingPicturesAhead? = nil
}
