/**
 * File: InteractionHintPlacement.swift
 * ------------------------------------
 * Layer: UI
 * Description: Where a hint's card goes: beside or below the point it is about, never over it, never over the first
 *              lines of the page, always inside the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import CoreGraphics

enum InteractionHintPlacement {
    /// Space between the point and the card, and between the card and the page's edge.
    static let gap: CGFloat = 12
    /// The card's widest side.
    static let maximumWidth: CGFloat = 320
    /// The page's top lines, which the card never covers: the first lines of a note or a PDF's
    /// top edge are where a person reads and starts.
    static let reservedTopHeight: CGFloat = 120

    /// The card's width in a container: its widest side, less in a narrow window.
    static func width(in container: CGRect) -> CGFloat { min(maximumWidth, container.width - 2 * gap) }

    /// Where a card of `size` goes for the point or the line `anchor`, in the coordinates of
    /// `container`: below it, else beside it (the side with room), else above it, never over
    /// the container's top lines. When none fits, at the container's bottom edge.
    static func frame(for size: CGSize, anchor: CGRect, in container: CGRect) -> CGRect {
        let room = container.insetBy(dx: gap, dy: gap)
        let topLimit = container.minY + reservedTopHeight
        let centeredX = clamped(anchor.midX - size.width / 2, size: size.width, lower: room.minX, upper: room.maxX)
        let centeredY = clamped(anchor.midY - size.height / 2, size: size.height, lower: max(room.minY, topLimit), upper: room.maxY)
        let candidates = [
            CGRect(origin: CGPoint(x: centeredX, y: anchor.maxY + gap), size: size),
            CGRect(origin: CGPoint(x: anchor.maxX + gap, y: centeredY), size: size),
            CGRect(origin: CGPoint(x: anchor.minX - gap - size.width, y: centeredY), size: size),
            CGRect(origin: CGPoint(x: centeredX, y: anchor.minY - gap - size.height), size: size)
        ]
        let anchorWithGap = anchor.insetBy(dx: -gap / 2, dy: -gap / 2)
        for candidate in candidates where room.contains(candidate) && candidate.minY >= topLimit && !candidate.intersects(anchorWithGap) {
            return candidate
        }
        return bottomFrame(for: size, in: container)
    }

    /// Where a hint about no point goes: centered at the container's bottom edge, above the
    /// bottom inset, away from the top lines.
    static func bottomFrame(for size: CGSize, in container: CGRect, bottomInset: CGFloat = 0) -> CGRect {
        CGRect(x: container.midX - size.width / 2, y: container.maxY - bottomInset - gap - size.height, width: size.width, height: size.height)
    }

    private static func clamped(_ origin: CGFloat, size: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        min(max(origin, lower), max(lower, upper - size))
    }
}
