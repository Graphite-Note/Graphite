/**
 * File: SplitDividerDrag.swift
 * ----------------------------
 * Layer: UI
 * Description: A drag of the divider between the two sides, kept apart from the saved layout until it ends; on the
 *              iPad and the iPhone it follows the finger a little past the range a split may have.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 04/12/2026
 */

import CoreGraphics
import GraphiteCore

/// A drag of the divider between the two sides. While it lasts the split is this drag's own
/// state, which the panes draw; the layout takes the fraction once, when the drag ends. The
/// layout is saved with every change, so assigning each frame of the drag to it wrote the
/// tab layout to the device many times a second.
struct SplitDividerDrag: Equatable {
    private var startFraction: Double?
    /// Where the divider is while it is dragged; nil when it is not.
    private(set) var fraction: Double?

    /// The split after the finger moved `translation` from where the drag began, at a layout
    /// that was split at `layoutFraction` then, within the range a split may have.
    /// `translation` and `availableLength` run along the split: across for sides side by side,
    /// down for sides one above the other.
    /// - Parameter overshoot: Whether the divider stops at the range's ends or follows the finger past them, giving less
    ///   the further it pulls (`SplitDividerRelease.overshootCeilingPoints`), where pulling on closes a side.
    mutating func change(translation: CGFloat, availableLength: CGFloat, layoutFraction: Double,
                         overshoot: Overshoot = .stopsAtRange) -> Double {
        let start = startFraction ?? layoutFraction
        startFraction = start
        let range = TabLayout.splitFractionRange
        let length = Double(max(availableLength, 1))
        let unbounded = start + Double(translation) / length
        let moved: Double
        switch overshoot {
        case .stopsAtRange:
            moved = min(max(unbounded, range.lowerBound), range.upperBound)
        case .rubberBands:
            moved = GestureMotion.rubberBanded(unbounded * length, lower: range.lowerBound * length, upper: range.upperBound * length,
                                               ceiling: SplitDividerRelease.overshootCeilingPoints) / length
        }
        fraction = moved
        return moved
    }

    /// How the divider follows a finger past the range a split may have.
    enum Overshoot {
        /// It stops at the range's ends: the Mac's.
        case stopsAtRange
        /// It follows a little, giving less the further the finger pulls: the iPad's and the iPhone's.
        case rubberBands

        #if canImport(UIKit)
        static let current = Overshoot.rubberBands
        #else
        static let current = Overshoot.stopsAtRange
        #endif
    }

    /// Ends the drag, returning the split to give the layout; nil when the divider did not move.
    mutating func end() -> Double? {
        defer { startFraction = nil; fraction = nil }
        return fraction
    }
}
