/**
 * File: LibraryTileMenuPreview.swift
 * ----------------------------------
 * Layer: UI
 * Description: What the iPad shows above a library tile's menu: the file's first page or picture, larger than its tile,
 *              under its name.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// The library's own picture of a file, at the size its preview was drawn for.
struct LibraryTileMenuPreview: View {
    let entry: VaultEntry
    let displayName: String
    let library: LibraryModel

    /// The picture's longer side is `LibraryModel.previewPixels`, two pixels to a point on an iPad.
    static let pictureHeight = CGFloat(LibraryModel.previewPixels) / 2

    var body: some View {
        VStack(spacing: 12) {
            LibraryFileArtwork(entry: entry, preview: library.visiblePreviews[entry.path])
                .frame(width: Self.pictureHeight, height: Self.pictureHeight)
            Text(displayName).font(.headline).lineLimit(2).multilineTextAlignment(.center)
        }
        .padding(16)
        .background(.background)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of \(displayName)")
    }
}
