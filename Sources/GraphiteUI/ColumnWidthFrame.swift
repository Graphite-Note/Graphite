/**
 * File: ColumnWidthFrame.swift
 * ----------------------------
 * Layer: UI
 * Description: Lays a reading-view block out at the width of a printed page's or a slide's column, or wider when it
 *              cannot narrow to it, so that the block can be drawn smaller to fit.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// Offers its content the column's width and is that wide, or as wide as the content when it
/// cannot narrow to it. A flexible frame with only a least width kept the column's width.
struct ColumnWidthFrame: Layout {
    let columnWidth: CGFloat

    /// How much wider than its column, in points, a block still counts as fitting it: the widths of its parts are rounded up.
    static let widthTolerance: CGFloat = 1.5
    /// The most widths tried until the content keeps to the one it is offered.
    private static let maximumOfferedWidths = 3

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let contentSize = fittedContent(of: subviews).size
        return CGSize(width: max(columnWidth, contentSize.width), height: contentSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: fittedContent(of: subviews).proposal)
    }

    /// The content's size and the width offered for it. Content that cannot narrow to the column is offered the width it
    /// takes: a callout as wide as its table drew the picture beside the table that wide too, taller than it had said, over
    /// the block above.
    private func fittedContent(of subviews: Subviews) -> (size: CGSize, proposal: ProposedViewSize) {
        var offeredWidth = columnWidth
        var size = subviews.first?.sizeThatFits(ProposedViewSize(width: offeredWidth, height: nil)) ?? .zero
        for _ in 1..<Self.maximumOfferedWidths where size.width > offeredWidth + Self.widthTolerance {
            offeredWidth = size.width
            size = subviews.first?.sizeThatFits(ProposedViewSize(width: offeredWidth, height: nil)) ?? .zero
        }
        return (size, ProposedViewSize(width: offeredWidth, height: nil))
    }
}
