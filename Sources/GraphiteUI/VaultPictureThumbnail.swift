/**
 * File: VaultPictureThumbnail.swift
 * ---------------------------------
 * Layer: UI
 * Description: A small picture of a vault's picture file, drawn where a picture is chosen or written (link suggestions,
 *              the vault's picture picker, a property's value, the cover's row) in place of a generic photo symbol.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// The picture at `location`, filling `size` with rounded corners, decoded through the reading view's image cache at the
/// pixels it is shown at. The symbol shows while it is read, and stays for a file that is not a picture or cannot be read.
/// Asked for 2026-12-11: "rather than showing a blank preview of what this image is … show like a small preview rather
/// than just a small random image icon".
struct VaultPictureThumbnail: View {
    let location: URL?
    var size = CGSize(width: 28, height: 28)
    var fallbackSymbol = "photo"
    var cornerRadius: CGFloat = 5
    @Environment(\.displayScale) private var displayScale
    @State private var shown: (location: URL, thumbnail: ReadingThumbnail)?

    /// The pixels the picture is decoded at: its width when it fills `size` at `scale`, at least 64 for a wide picture,
    /// whose height is then the side that fills.
    static func decodedPixelWidth(for size: CGSize, scale: CGFloat) -> Int {
        max(64, Int((max(size.width, size.height) * scale * 2).rounded(.up)))
    }

    var body: some View {
        Group {
            if let shown, shown.location == location {
                Image(decorative: shown.thumbnail.image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.separator, lineWidth: 0.5))
            } else {
                Image(systemName: fallbackSymbol).foregroundStyle(.secondary).frame(width: size.width, height: size.height)
            }
        }
        .accessibilityHidden(true)
        .task(id: location) {
            guard let location else { shown = nil; return }
            let pixelWidth = Self.decodedPixelWidth(for: size, scale: displayScale)
            if let cached = ReadingImageCache.shared.lastThumbnail(for: location, kind: .inline, displayPixelWidth: pixelWidth) {
                shown = (location, cached)
            }
            let pictureCache = ReadingImageCache.shared
            guard let thumbnail = try? await pictureCache.thumbnail(for: location, kind: .inline, displayPixelWidth: pixelWidth), // Unreadable: the symbol.
                  !Task.isCancelled else { return }
            shown = (location, thumbnail)
        }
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
