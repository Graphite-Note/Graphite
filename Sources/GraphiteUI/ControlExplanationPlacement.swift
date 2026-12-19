/**
 * File: ControlExplanationPlacement.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Where a button's explanation bubble goes: below a button in the upper half of the screen, above one in
 *              the lower half, never over the button, always inside the screen's safe area, with its arrow at the
 *              button's middle.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import CoreGraphics

enum ControlExplanationPlacement {
    /// Space between the button and the arrow's tip, and between the bubble and the screen's edge.
    static let gap: CGFloat = 8
    static let margin: CGFloat = 12
    /// The bubble's widest side.
    static let maximumWidth: CGFloat = 300
    /// The arrow's height and its half width.
    static let arrowHeight: CGFloat = 8
    static let arrowHalfWidth: CGFloat = 9
    /// How far the arrow keeps from the bubble's rounded corners.
    static let cornerKeepOut: CGFloat = 20

    /// The bubble's frame, which includes its arrow, and where the arrow is.
    struct Layout: Equatable {
        var frame: CGRect
        /// True when the bubble is below the button, its arrow on its top edge pointing up.
        var pointsUp: Bool
        /// The arrow's middle, in the bubble's own coordinates.
        var arrowMidX: CGFloat
    }

    /// The bubble's width in a container: its widest side, less on a narrow screen.
    static func width(in safeArea: CGRect) -> CGFloat { min(maximumWidth, safeArea.width - 2 * margin) }

    /// Lays out a bubble whose body (without its arrow) is `bodySize`, for the button at `anchor`, inside `safeArea`
    /// (all in the window's coordinates).
    static func layout(bodySize: CGSize, anchor: CGRect, safeArea: CGRect) -> Layout {
        let height = bodySize.height + arrowHeight
        let room = safeArea.insetBy(dx: margin, dy: margin)
        let spaceBelow = room.maxY - (anchor.maxY + gap)
        let spaceAbove = (anchor.minY - gap) - room.minY
        // Below a button in the upper half, as the system's popovers from a top bar; above one in the lower half, as
        // from a bottom bar or the keyboard's bar. The other side when that side has no room.
        let prefersBelow = anchor.midY < safeArea.midY
        let pointsUp = prefersBelow ? (spaceBelow >= height || spaceBelow >= spaceAbove) : !(spaceAbove >= height || spaceAbove >= spaceBelow)
        let y = pointsUp ? anchor.maxY + gap : anchor.minY - gap - height
        let x = min(max(anchor.midX - bodySize.width / 2, room.minX), max(room.minX, room.maxX - bodySize.width))
        let arrowMidX = min(max(anchor.midX - x, cornerKeepOut), max(cornerKeepOut, bodySize.width - cornerKeepOut))
        return Layout(frame: CGRect(x: x, y: y, width: bodySize.width, height: height), pointsUp: pointsUp, arrowMidX: arrowMidX)
    }
}
