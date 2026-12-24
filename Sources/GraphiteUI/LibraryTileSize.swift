/**
 * File: LibraryTileSize.swift
 * ---------------------------
 * Layer: UI
 * Description: The size of a library tile's picture and its growth with the text size, the same on every device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics

enum LibraryTileSize {
    /// The picture's height at the default text size; the folder symbol fills most of it.
    static let baseArtworkHeightPoints: CGFloat = 120
    /// Larger text makes the tile larger with it, up to this factor, so a column still fits the screen.
    static let maximumTextScale: CGFloat = 2

    static func artworkHeight(textScale: CGFloat) -> CGFloat { baseArtworkHeightPoints * min(textScale, maximumTextScale) }
}
