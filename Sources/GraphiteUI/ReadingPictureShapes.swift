/**
 * File: ReadingPictureShapes.swift
 * --------------------------------
 * Layer: UI
 * Description: The shapes of a note's pictures, read from the files' headers while the reading view is built, so each
 *              picture's room is there before its pixels are.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The width over height, and the pixels, of pictures, by file and version. Read off the main thread by the builder of the reading view,
/// asked by the blocks as they are laid out.
final class ReadingPictureShapes: @unchecked Sendable {
    // Sendable by hand: NSCache is thread-safe, and the class has no other mutable state.
    static let shared = ReadingPictureShapes()
    private static let rememberedPictureCount = 4000

    private final class Entry {
        let modificationSeconds: Int
        let byteCount: Int64
        /// As shown upright; nil for a file that is no picture.
        let pixelSize: CGSize?

        init(modificationSeconds: Int, byteCount: Int64, pixelSize: CGSize?) {
            self.modificationSeconds = modificationSeconds; self.byteCount = byteCount; self.pixelSize = pixelSize
        }
    }

    private let entries = NSCache<NSString, Entry>()

    init() { entries.countLimit = Self.rememberedPictureCount }

    /// The shape last read, without looking at the file.
    func aspectRatio(of location: URL) -> CGFloat? { pixelSize(of: location).map { size in size.width / size.height } }

    /// The file's own pixels, as last read.
    private func pixelSize(of location: URL) -> CGSize? { entries.object(forKey: Self.key(location))?.pixelSize }

    /// How many pixels wide a picture inside a line is decoded, which without a width of its own is its width in points;
    /// nil while its shape is not known, and for a drawing of lines, which has no pixels of its own.
    func inlinePixelWidth(of location: URL) -> Double? {
        guard !["svg", "pdf"].contains(location.pathExtension.lowercased()), let size = pixelSize(of: location) else { return nil }
        let kind = ReadingThumbnailKind.inline
        let limit = PreviewPixelLimit(maximumPixelDimension: kind.maximumDimension, displayPixelWidth: kind.maximumDimension)
        let longestSide = Double(limit.longestPixelSide(forWidth: size.width, height: size.height))
        return (size.width * min(1, longestSide / max(size.width, size.height))).rounded()
    }

    /// Reads the shape from the file's header unless it is known for this version of the file. A file that is not on the
    /// device is left alone: reading it would wait for its download.
    func read(_ location: URL) {
        var status = stat()
        guard lstat(location.path, &status) == 0, status.st_flags & UInt32(SF_DATALESS) == 0 else { return }
        let modificationSeconds = status.st_mtimespec.tv_sec, byteCount = Int64(status.st_size)
        if let known = entries.object(forKey: Self.key(location)), known.modificationSeconds == modificationSeconds, known.byteCount == byteCount { return }
        entries.setObject(Entry(modificationSeconds: modificationSeconds, byteCount: byteCount, pixelSize: Self.headerPixelSize(of: location)),
                          forKey: Self.key(location))
    }

    private static func headerPixelSize(of location: URL) -> CGSize? {
        guard let size = PictureNaturalSize.measure(ofImageAt: location)?.shownPixelSize, size.width > 0, size.height > 0 else { return nil }
        return size
    }

    private static func key(_ location: URL) -> NSString { location.standardizedFileURL.path as NSString }
}

/// What stands where a picture will be: its room, empty for a moment, then a quiet field with a progress wheel. A picture
/// of unknown shape gets a line's worth of room.
struct ReadingPicturePlaceholder: View {
    let aspectRatio: CGFloat?
    let displaySize: EmbedDisplaySize?
    var maximumHeight: CGFloat? = nil

    var body: some View {
        if let aspectRatio {
            field
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: EmbeddedImageDisplayWidth.width(ofAspectRatio: aspectRatio, displaySize: displaySize,
                                                                 maximumHeight: maximumHeight) ?? .infinity,
                       alignment: .leading)
        } else {
            ProgressView().appearsAfterDelay().frame(maxWidth: .infinity, minHeight: 60)
        }
    }

    private var field: some View {
        Rectangle()
            .fill(.quaternary.opacity(0.4))
            .overlay { ProgressView() }
            .appearsAfterDelay()
    }
}
