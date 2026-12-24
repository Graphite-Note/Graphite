/**
 * File: PDFMarkupShapeStyle.swift
 * -------------------------------
 * Layer: UI
 * Description: The shape or strip of tape the Mac's Shapes tool draws next, with its border colour, fill and line width, kept on the
 *              device by one stored name, and the colours offered for shapes on the Mac and the iPad, where a colour
 *              chosen in the picker is kept with the favorite colours.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// The kind, border colour, fill and line width of the next shape the Shapes tool draws,
/// chosen in the markup row and kept on the device as `rectangle medium #000000 none`. While Tape is chosen in place of a
/// kind, the tool lays strips of `tapeColor`; that is kept as two more words, `#f2c879 tape`, or the colour alone.
struct PDFMarkupShapeStyle: Hashable, Sendable, RawRepresentable {
    var kind: PDFShapeKind
    var borderColor: PDFTextColor
    /// The inside of a rectangle, oval or polygon; nil leaves it clear.
    var fillColor: PDFTextColor?
    var width: PDFMarkupInkWidth
    /// Whether the tool lays tape instead of drawing the kind, whose look waits for the next shape.
    var isTape = false
    /// The colour of tape, apart from the shapes' own so that neither changes the other.
    var tapeColor = PDFShape.defaultTapeColor

    static let `default` = PDFMarkupShapeStyle(kind: .rectangle, borderColor: .black, fillColor: nil, width: .medium)
    private static let noFillName = "none"
    private static let tapeName = "tape"

    init(kind: PDFShapeKind, borderColor: PDFTextColor, fillColor: PDFTextColor?, width: PDFMarkupInkWidth, isTape: Bool = false,
         tapeColor: PDFTextColor = PDFShape.defaultTapeColor) {
        self.kind = kind
        self.borderColor = borderColor
        self.fillColor = fillColor
        self.width = width
        self.isTape = isTape
        self.tapeColor = tapeColor
    }

    /// The look of a shape on the page, its line width the nearest of the row's.
    init(shape: PDFShape) {
        guard !shape.isTape else {
            let next = PDFMarkupShapeStyle.default
            self.init(kind: next.kind, borderColor: next.borderColor, fillColor: next.fillColor, width: next.width, isTape: true, tapeColor: shape.tapeColor)
            return
        }
        let nearestWidth = PDFMarkupInkWidth.allCases.min { first, second in
            abs(first.points - shape.lineWidth) < abs(second.points - shape.lineWidth)
        } ?? .medium
        self.init(kind: shape.kind, borderColor: shape.borderColor, fillColor: shape.fillColor, width: nearestWidth)
    }

    /// This style once a shape is selected: the shape's own look, or, for a strip of tape, its colour. The look of the
    /// other stays for the next one drawn. A polygon or polyline, which the tool does not draw, leaves the kind as it was.
    func following(_ shape: PDFShape) -> PDFMarkupShapeStyle {
        guard shape.isTape else {
            var following = PDFMarkupShapeStyle(shape: shape)
            following.tapeColor = tapeColor
            if shape.kind.hasVertices { following.kind = kind }
            return following
        }
        var following = self
        following.isTape = true
        following.tapeColor = shape.tapeColor
        return following
    }

    var rawValue: String {
        let look = "\(kind.rawValue) \(width.rawValue) \(borderColor.hex) \(fillColor?.hex ?? Self.noFillName)"
        guard isTape || tapeColor != PDFShape.defaultTapeColor else { return look }
        return look + " " + tapeColor.hex + (isTape ? " " + Self.tapeName : "")
    }

    /// The style kept under a name, or nil for a name no style has, such as one from a newer version.
    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard (4...6).contains(parts.count), let kind = PDFShapeKind(rawValue: parts[0]), PDFShapeKind.drawnByDragging.contains(kind),
              let width = PDFMarkupInkWidth(rawValue: parts[1]), let borderColor = PDFTextColor(hex: parts[2]) else { return nil }
        let fillColor: PDFTextColor?
        if parts[3] == Self.noFillName {
            fillColor = nil
        } else {
            guard let color = PDFTextColor(hex: parts[3]) else { return nil }
            fillColor = color
        }
        guard parts.count > 4 else {
            self.init(kind: kind, borderColor: borderColor, fillColor: fillColor, width: width)
            return
        }
        guard let tapeColor = PDFTextColor(hex: parts[4]), parts.count == 5 || parts[5] == Self.tapeName else { return nil }
        self.init(kind: kind, borderColor: borderColor, fillColor: fillColor, width: width, isTape: parts.count == 6, tapeColor: tapeColor)
    }

    /// A shape of this style, or a strip of tape, between two points of a page.
    func shape(from start: CGPoint, to end: CGPoint) -> PDFShape {
        if isTape { return PDFShape.tape(from: start, to: end, color: tapeColor) }
        return PDFShape(kind: kind, start: start, end: end, borderColor: borderColor, fillColor: fillColor, lineWidth: width.points)
    }

    /// `shape` with this style's colours and width; its kind and place stay. Tape takes the tape's colour alone. A width
    /// another application gave it, which the row shows as the nearest of its own, stays as well until another one is
    /// chosen, and a filled box without a border gets none by another fill; without its fill it gets one, or nothing of it
    /// would show.
    func restyling(_ shape: PDFShape) -> PDFShape {
        if shape.isTape { return shape.recoloringTape(tapeColor) }
        let staysFilledWithoutBorder = fillColor != nil && fillColor?.hex != shape.fillColor?.hex
        let keepsLineWidth = width == PDFMarkupShapeStyle(shape: shape).width && (shape.lineWidth > 0 || staysFilledWithoutBorder)
        var lineEndings = shape.lineEndings
        // An arrow's filled head has the colour of its line, and keeps it.
        if lineEndings?.fillColor == shape.borderColor { lineEndings?.fillColor = borderColor }
        // The shape itself with another look, so a polygon keeps its corners.
        var restyled = shape
        restyled.borderColor = borderColor
        restyled.fillColor = shape.kind.canBeFilled ? fillColor : nil
        restyled.lineWidth = keepsLineWidth ? shape.lineWidth : width.points
        restyled.lineEndings = lineEndings
        return restyled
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
