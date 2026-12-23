/**
 * File: PDFMarkupShapeStyle.swift
 * -------------------------------
 * Layer: UI
 * Description: The shape the Mac's Shapes tool draws next, with its border colour, fill and line width, kept on the
 *              device by one stored name, and the colours offered for shapes on the Mac and the iPad, where a colour
 *              chosen in the picker is kept with the favorite colours.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// The kind, border colour, fill and line width of the next shape the Shapes tool draws,
/// chosen in the markup row and kept on the device as `rectangle medium #000000 none`.
struct PDFMarkupShapeStyle: Hashable, Sendable, RawRepresentable {
    var kind: PDFShapeKind
    var borderColor: PDFTextColor
    /// The inside of a rectangle or oval; nil leaves it clear.
    var fillColor: PDFTextColor?
    var width: PDFMarkupInkWidth

    static let `default` = PDFMarkupShapeStyle(kind: .rectangle, borderColor: .black, fillColor: nil, width: .medium)
    private static let noFillName = "none"

    init(kind: PDFShapeKind, borderColor: PDFTextColor, fillColor: PDFTextColor?, width: PDFMarkupInkWidth) {
        self.kind = kind
        self.borderColor = borderColor
        self.fillColor = fillColor
        self.width = width
    }

    /// The look of a shape on the page, its line width the nearest of the row's.
    init(shape: PDFShape) {
        let nearestWidth = PDFMarkupInkWidth.allCases.min { first, second in
            abs(first.points - shape.lineWidth) < abs(second.points - shape.lineWidth)
        } ?? .medium
        self.init(kind: shape.kind, borderColor: shape.borderColor, fillColor: shape.fillColor, width: nearestWidth)
    }

    var rawValue: String { "\(kind.rawValue) \(width.rawValue) \(borderColor.hex) \(fillColor?.hex ?? Self.noFillName)" }

    /// The style kept under a name, or nil for a name no style has, such as one from a newer version.
    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 4, let kind = PDFShapeKind(rawValue: parts[0]), let width = PDFMarkupInkWidth(rawValue: parts[1]),
              let borderColor = PDFTextColor(hex: parts[2]) else { return nil }
        let fillColor: PDFTextColor?
        if parts[3] == Self.noFillName {
            fillColor = nil
        } else {
            guard let color = PDFTextColor(hex: parts[3]) else { return nil }
            fillColor = color
        }
        self.init(kind: kind, borderColor: borderColor, fillColor: fillColor, width: width)
    }

    /// A shape of this style between two points of a page.
    func shape(from start: CGPoint, to end: CGPoint) -> PDFShape {
        PDFShape(kind: kind, start: start, end: end, borderColor: borderColor, fillColor: fillColor, lineWidth: width.points)
    }

    /// `shape` with this style's colours and width; its kind and place stay. A width another application gave it, which
    /// the row shows as the nearest of its own, stays as well until another one is chosen, and a filled box without a
    /// border gets none by another fill; without its fill it gets one, or nothing of it would show.
    func restyling(_ shape: PDFShape) -> PDFShape {
        let staysFilledWithoutBorder = fillColor != nil && fillColor?.hex != shape.fillColor?.hex
        let keepsLineWidth = width == PDFMarkupShapeStyle(shape: shape).width && (shape.lineWidth > 0 || staysFilledWithoutBorder)
        var lineEndings = shape.lineEndings
        // An arrow's filled head has the colour of its line, and keeps it.
        if lineEndings?.fillColor == shape.borderColor { lineEndings?.fillColor = borderColor }
        return PDFShape(name: shape.name, kind: shape.kind, start: shape.start, end: shape.end, borderColor: borderColor, fillColor: fillColor,
                        lineWidth: keepsLineWidth ? shape.lineWidth : width.points, author: shape.author, contents: shape.contents,
                        dashLengths: shape.dashLengths, lineEndings: lineEndings, opacity: shape.opacity)
    }
}

/// The colours the Mac's row and the iPad's shape menu offer for ink, text and shapes: black, then the favourite
/// colours of Settings › Colors.
enum PDFMarkupRowColors {
    /// The colours, with `currentColor` last when it is none of them (one chosen in the colour
    /// panel, or a selected shape's), so it shows ticked. No two have one name, which the views tell them apart by:
    /// Settings › Colors lets two favourites have one, and one be called Black.
    static func choices(storedPalette: Data?, including currentColor: PDFTextColor? = nil) -> [(name: String, color: PDFTextColor)] {
        var choices: [(name: String, color: PDFTextColor)] = [("Black", .black)]
        for favorite in GraphitePreferences.colorPalette(decoding: storedPalette) {
            guard let color = PDFTextColor(hex: favorite.hex) else { continue }
            let name = favorite.displayName
            guard let sameNamed = choices.first(where: { choice in choice.name == name }) else {
                choices.append((name, color))
                continue
            }
            let nameWithHex = "\(name) (\(color.hex.uppercased()))"
            if sameNamed.color != color, !choices.contains(where: { choice in choice.name == nameWithHex }) { choices.append((nameWithHex, color)) }
        }
        guard let currentColor, !choices.contains(where: { choice in choice.color == currentColor }) else { return choices }
        return choices + [(currentColor.hex.uppercased(), currentColor)]
    }

    /// The stored favorite colors with a colour chosen in the colour panel kept among them, so it stays a swatch of the row
    /// (and of the Pencil bar and the notes' Color menus) after the tool moves on to another colour; unchanged for black
    /// and for a colour the list has.
    static func keeping(_ chosen: PDFTextColor, inStoredPalette storedPalette: Data?) -> Data? {
        guard chosen != .black else { return storedPalette }
        let favorites = GraphitePreferences.colorPalette(decoding: storedPalette)
        let kept = FavoriteColorEditing.adding(hex: chosen.hex, to: favorites)
        guard kept.count > favorites.count else { return storedPalette }
        return (try? JSONEncoder().encode(kept)) ?? storedPalette // A list of names and hexes always encodes.
    }
}
