/**
 * File: CropFrameSides.swift
 * --------------------------
 * Layer: UI
 * Description: The sides of a crop frame a handle moves: one for a handle in the middle of a side, two for a corner's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics

/// The sides of a crop frame a handle moves: one for a handle in the middle of a side, two for a
/// corner's. The other sides stay where they are.
struct CropFrameSides: OptionSet, Hashable {
    let rawValue: Int

    static let left = CropFrameSides(rawValue: 1 << 0)
    static let right = CropFrameSides(rawValue: 1 << 1)
    static let top = CropFrameSides(rawValue: 1 << 2)
    static let bottom = CropFrameSides(rawValue: 1 << 3)

    /// The sides with a handle in their middle.
    static let singleSides: [CropFrameSides] = [.left, .right, .top, .bottom]

    /// Whether the side runs from top to bottom, so its handle is upright and moves sideways.
    var isUpright: Bool { !isDisjoint(with: [.left, .right]) }

    /// The middle of a single side of `bounds`.
    func middle(of bounds: CGRect) -> CGPoint {
        CGPoint(x: contains(.left) ? bounds.minX : contains(.right) ? bounds.maxX : bounds.midX,
                y: contains(.top) ? bounds.minY : contains(.bottom) ? bounds.maxY : bounds.midY)
    }

    /// The frame with these sides moved by `translation` and the others kept, inside the
    /// limits and no smaller than the minimum side.
    func cropping(_ frame: CGRect, byDragging translation: CGPoint, minimumSideLength: CGFloat, within limits: CGRect) -> CGRect {
        let side = min(minimumSideLength, limits.width, limits.height)
        var minimumX = frame.minX, maximumX = frame.maxX, minimumY = frame.minY, maximumY = frame.maxY
        if contains(.right) {
            maximumX = min(max(frame.maxX + translation.x, minimumX + side), limits.maxX)
        } else if contains(.left) {
            minimumX = max(min(frame.minX + translation.x, maximumX - side), limits.minX)
        }
        if contains(.bottom) {
            maximumY = min(max(frame.maxY + translation.y, minimumY + side), limits.maxY)
        } else if contains(.top) {
            minimumY = max(min(frame.minY + translation.y, maximumY - side), limits.minY)
        }
        return CGRect(x: minimumX, y: minimumY, width: maximumX - minimumX, height: maximumY - minimumY)
    }
}
