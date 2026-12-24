/**
 * File: LibraryGridTileMetrics.swift
 * ----------------------------------
 * Layer: UI
 * Description: The sizes of the library's tiles on the iPad and the iPhone at a text size: their fonts, the height of the
 *              picture, and how high a tile with a given name is.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

/// What the sizes of a tile depend on.
struct LibraryGridTileSizing: Equatable {
    let artworkHeight: CGFloat
    let dynamicTypeSize: DynamicTypeSize
    /// Bold Text, which widens the names.
    let legibilityWeight: LegibilityWeight?
    let displayScale: CGFloat
}

/// The sizes of a tile's parts and the measuring of its name.
@MainActor
final class LibraryGridTileMetrics {
    /// Round the whole tile, inside the mark of a chosen one.
    static let cardPadding: CGFloat = 4
    /// Round the picture, inside the mark of a folder a drag is held over.
    static let artworkPadding: CGFloat = 6
    /// Between the picture, the name and the date.
    static let spacing: CGFloat = 6
    /// Between a tag's dot or a note's icon and the name.
    nonisolated static let accessorySpacing: CGFloat = 4
    nonisolated static let tagDotSide: CGFloat = 9
    static let maximumTagDots = 3
    static let noteIconPointSize: CGFloat = 13
    /// Names wrap to this many lines, and at accessibility text sizes to more, so a long name is read in full.
    private static let nameLineLimit = 2
    private static let accessibilityNameLineLimit = 6

    let sizing: LibraryGridTileSizing
    let nameFont: UIFont
    let subtitleFont: UIFont
    /// "In iCloud" under the cloud of a file that is not on the device.
    let kindCaptionFont: UIFont
    let nameLineLimit: Int
    let subtitleHeight: CGFloat
    private let measuringLabel = UILabel()

    init(sizing: LibraryGridTileSizing) {
        self.sizing = sizing
        let traits = UITraitCollection { traits in
            traits.preferredContentSizeCategory = UIContentSizeCategory(sizing.dynamicTypeSize)
            traits.legibilityWeight = sizing.legibilityWeight == .bold ? .bold : .regular
        }
        nameFont = .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).pointSize,
                               weight: sizing.legibilityWeight == .bold ? .bold : .medium)
        subtitleFont = .preferredFont(forTextStyle: .caption1, compatibleWith: traits)
        kindCaptionFont = .preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        nameLineLimit = sizing.dynamicTypeSize.isAccessibilitySize ? Self.accessibilityNameLineLimit : Self.nameLineLimit
        subtitleHeight = Self.roundedUp(subtitleFont.lineHeight, scale: sizing.displayScale)
        measuringLabel.numberOfLines = nameLineLimit
        measuringLabel.font = nameFont
    }

    /// The name's size in a tile `width` wide, beside dots or an icon that take `accessoryWidth`.
    func nameSize(_ name: String, tileWidth width: CGFloat, accessoryWidth: CGFloat) -> CGSize {
        let availableWidth = max(width - 2 * Self.cardPadding - accessoryWidth, 0)
        measuringLabel.text = name
        let size = measuringLabel.sizeThatFits(CGSize(width: availableWidth, height: .greatestFiniteMagnitude))
        let scale = sizing.displayScale
        return CGSize(width: min(Self.roundedUp(size.width, scale: scale), availableWidth), height: Self.roundedUp(size.height, scale: scale))
    }

    /// The tile's height around a name `nameHeight` high.
    func tileHeight(nameHeight: CGFloat) -> CGFloat {
        nameTop + nameHeight + Self.spacing + subtitleHeight + Self.cardPadding
    }

    /// The height of most tiles: a name of one line.
    var singleLineTileHeight: CGFloat { tileHeight(nameHeight: Self.roundedUp(nameFont.lineHeight, scale: sizing.displayScale)) }

    /// Where the name starts, under the picture.
    var nameTop: CGFloat { Self.cardPadding + sizing.artworkHeight + 2 * Self.artworkPadding + Self.spacing }

    private static func roundedUp(_ length: CGFloat, scale: CGFloat) -> CGFloat {
        let pixelsPerPoint = max(scale, 1)
        return (length * pixelsPerPoint).rounded(.up) / pixelsPerPoint
    }
}
#endif
