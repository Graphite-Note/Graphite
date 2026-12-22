/**
 * File: SplitSidesLayout.swift
 * ----------------------------
 * Layer: UI
 * Description: The places of the documents area's sides: one side alone, or two with the divider between them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// Lays out one side over the whole area, or a side, the divider and the other side in that order.
///
/// One layout for both, so a side stays the same view when the other opens or closes: with a stack made only for two
/// sides, SwiftUI took down the side that stayed, with its editor, its tab bar and its toolbar, and made them again.
struct SplitSidesLayout: Layout {
    let direction: SplitDirection
    /// The first side's part of the length the divider leaves.
    var fraction: Double
    let dividerThickness: CGFloat

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    /// The lengths along the split of the first side, the divider and the second side.
    static func lengths(of splitLength: CGFloat, fraction: Double, dividerThickness: CGFloat) -> [CGFloat] {
        let sharedLength = availableLength(of: splitLength, dividerThickness: dividerThickness)
        let firstSideLength = sharedLength * fraction
        return [firstSideLength, dividerThickness, sharedLength - firstSideLength]
    }

    /// The length the two sides share, which a drag of the divider is a part of.
    static func availableLength(of splitLength: CGFloat, dividerThickness: CGFloat) -> CGFloat { max(splitLength - dividerThickness, 1) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else {
            for subview in subviews { subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size)) }
            return
        }
        let isSideBySide = direction == .sideBySide
        var start = isSideBySide ? bounds.minX : bounds.minY
        let lengths = Self.lengths(of: isSideBySide ? bounds.width : bounds.height, fraction: fraction, dividerThickness: dividerThickness)
        for (subview, length) in zip(subviews, lengths) {
            let frame = isSideBySide ? CGRect(x: start, y: bounds.minY, width: length, height: bounds.height)
                                     : CGRect(x: bounds.minX, y: start, width: bounds.width, height: length)
            subview.place(at: CGPoint(x: frame.midX, y: frame.midY), anchor: .center, proposal: ProposedViewSize(frame.size))
            start += length
        }
    }
}
