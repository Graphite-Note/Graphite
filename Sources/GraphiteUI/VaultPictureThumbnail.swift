/**
 * File: VaultPictureThumbnail.swift
 * ---------------------------------
 * Layer: UI
 * Description: A small picture of a vault's picture file, drawn where a picture is chosen or written (link suggestions,
 *              the vault's picture picker, a property's value, the cover's row, the stickers) in place of a generic photo
 *              symbol.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// The picture at `location`, filling `size` with rounded corners or shown whole inside it, decoded through the reading
/// view's image cache at the pixels it is shown at. The symbol shows while it is read, and stays for a file that is not a
/// picture, cannot be read, or is only in the cloud without a thumbnail there.
/// Asked for 2026-12-11: "rather than showing a blank preview of what this image is … show like a small preview rather
/// than just a small random image icon".
struct VaultPictureThumbnail: View {
    let location: URL?
    var size = CGSize(width: 28, height: 28)
    var fallbackSymbol = "photo"
    var cornerRadius: CGFloat = 5
    /// `.fit` shows the whole picture, without corners or an edge, as a see-through sticker needs.
    var contentMode = ContentMode.fill
    /// A picture only in the cloud is downloaded, for a sticker about to be placed; elsewhere looking downloads nothing.
    var downloadsFromTheCloud = false
    @Environment(\.displayScale) private var displayScale
    @State private var shown: (location: URL, thumbnail: ReadingThumbnail)?

    private static let largestRowPictureSide: CGFloat = 80

    /// The pixels the picture is decoded at: its width when it fills `size` at `scale`, at least 64 for a wide picture,
    /// whose height is then the side that fills; in a grid's larger cells half as much again, which a photo's 4:3 needs, so
    /// that the cache holds more of them. A picture shown whole is never wider than `size`.
    static func decodedPixelWidth(for size: CGSize, scale: CGFloat, contentMode: ContentMode = .fill) -> Int {
        let longerSide = max(size.width, size.height)
        let widestSide = longerSide * (contentMode == .fill ? (longerSide > largestRowPictureSide ? 1.5 : 2) : 1)
        return max(64, Int((widestSide * scale).rounded(.up)))
    }

    var body: some View {
        Group {
            if let shown, shown.location == location {
                Image(decorative: shown.thumbnail.image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: contentMode == .fill ? cornerRadius : 0))
                    .overlay {
                        if contentMode == .fill { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.separator, lineWidth: 0.5) }
                    }
            } else {
                Image(systemName: fallbackSymbol).foregroundStyle(.secondary).frame(width: size.width, height: size.height)
            }
        }
        .accessibilityHidden(true)
        // A lazy grid or list keeps the state of what scrolled away: only the bounded cache keeps its picture then.
        .onAppear(perform: showCachedPicture)
        .onDisappear { shown = nil }
        .task(id: location) {
            guard let location else { shown = nil; return }
            showCachedPicture()
            guard let thumbnail = try? await readThumbnail(at: location), !Task.isCancelled else { return } // Unreadable: the symbol.
            shown = (location, thumbnail)
        }
    }

    private func readThumbnail(at location: URL) async throws -> ReadingThumbnail? {
        guard downloadsFromTheCloud else { return try await ReadingImageCache.shared.browsedThumbnail(for: location, pixelWidth: pixelWidth) }
        return try await ReadingImageCache.shared.thumbnail(for: location, kind: .inline, displayPixelWidth: pixelWidth)
    }

    private var pixelWidth: Int { Self.decodedPixelWidth(for: size, scale: displayScale, contentMode: contentMode) }

    private func showCachedPicture() {
        guard let location, let cached = ReadingImageCache.shared.lastBrowsedThumbnail(for: location, pixelWidth: pixelWidth) else { return }
        shown = (location, cached)
    }
}

extension EnvironmentValues {
    /// The folder of the window's vault, where a vault path's picture is read for `VaultPictureThumbnail`; nil before a
    /// vault is open.
    @Entry var vaultRoot: URL? = nil
}

extension VaultPath {
    /// Where this file is in the vault at `root` when it is a picture, for its thumbnail; nil for any other file.
    func pictureLocation(in root: URL?) -> URL? {
        guard let root, DocumentKind(path: self) == .image else { return nil }
        return try? url(in: root) // A path outside the vault: no thumbnail, the symbol.
    }
}
