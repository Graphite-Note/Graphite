/**
 * File: DragStartValue.swift
 * --------------------------
 * Layer: UI
 * Description: Remembers what a drag moves or resizes as the drag began, and forgets it when another drag begins, also when
 *              the end of the one before was never told.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics

/// A place or size as the drag under way began, which the drag's translation is added to. SwiftUI does not tell the end of a
/// drag whose release went to another app: a start kept until then made the next drag jump back to it (HUNT-911). A drag is
/// known by where it began.
struct DragStartValue<Value> {
    private var start: (location: CGPoint, value: Value)?

    var isDragging: Bool { start != nil }

    /// The value the drag from `startLocation` began with: `shownValue` when it is a new drag.
    mutating func value(ofDragFrom startLocation: CGPoint, shownValue: Value) -> Value {
        if let start, start.location == startLocation { return start.value }
        start = (startLocation, shownValue)
        return shownValue
    }

    mutating func end() { start = nil }
}
