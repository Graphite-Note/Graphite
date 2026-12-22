/**
 * File: LineFragmentHorizontalExtent.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Where characters stand on their line, whichever way their text runs: Live Preview draws formulas, pictures,
 *              bullets and a theme's backgrounds there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension ConcealedReplacementLayoutFragment {
    /// Where the characters of `range` stand on their line, from the fragment's left edge. A character's location is the
    /// edge its text runs from: in Hebrew or Arabic the right one, so the range's end lies left of its start, and where the
    /// two directions meet it can be the edge of the text beside. On a line with such letters only TextKit's segments tell.
    func horizontalExtent(of range: NSRange, in lineFragment: NSTextLineFragment) -> (minX: CGFloat, maxX: CGFloat) {
        let segments = horizontalSegments(of: range, in: lineFragment)
        return (segments.map(\.minX).min() ?? 0, segments.map(\.maxX).max() ?? 0)
    }

    /// Where the room kept for a formula or picture stands: of the characters of `range` one has the room and the others
    /// almost no width. In a Hebrew line after a Latin word the closing `$` stands on the other side of that word, so the
    /// extent of all of them would begin over it.
    func roomExtent(of range: NSRange, in lineFragment: NSTextLineFragment) -> (minX: CGFloat, maxX: CGFloat) {
        horizontalSegments(of: range, in: lineFragment).max { first, second in first.maxX - first.minX < second.maxX - second.minX } ?? (0, 0)
    }

    /// The pieces of the line the characters of `range` stand on, at least one; text that runs both ways can have several.
    private func horizontalSegments(of range: NSRange, in lineFragment: NSTextLineFragment) -> [(minX: CGFloat, maxX: CGFloat)] {
        let lineX = lineFragment.typographicBounds.minX
        let startX = lineX + lineFragment.locationForCharacter(at: range.location).x
        let endX = lineX + lineFragment.locationForCharacter(at: NSMaxRange(range)).x
        if startX < endX, !Self.hasRightToLeftCharacter(in: lineFragment) { return [(startX, endX)] }
        var segments: [(minX: CGFloat, maxX: CGFloat)] = []
        if let textLayoutManager, let contentManager = textLayoutManager.textContentManager,
           let start = contentManager.location(rangeInElement.location, offsetBy: range.location),
           let end = contentManager.location(start, offsetBy: range.length), let textRange = NSTextRange(location: start, end: end) {
            let fragmentX = layoutFragmentFrame.minX
            textLayoutManager.enumerateTextSegments(in: textRange, type: .standard, options: [.rangeNotRequired]) { _, segmentFrame, _, _ in
                segments.append((segmentFrame.minX - fragmentX, segmentFrame.maxX - fragmentX))
                return true
            }
        }
        return segments.isEmpty ? [(min(startX, endX), max(startX, endX))] : segments
    }

    /// Whether the line has a letter of Hebrew, Arabic or another script written from the right.
    private static func hasRightToLeftCharacter(in lineFragment: NSTextLineFragment) -> Bool {
        let text = lineFragment.attributedString.string as NSString, range = lineFragment.characterRange
        return (range.location..<min(NSMaxRange(range), text.length)).contains { location in
            switch text.character(at: location) {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: true
            default: false
            }
        }
    }
}
