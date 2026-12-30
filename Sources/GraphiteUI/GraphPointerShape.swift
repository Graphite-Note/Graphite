/**
 * File: GraphPointerShape.swift
 * -----------------------------
 * Layer: UI
 * Description: The Mac pointer over the graph: a pointing hand on a node, which a click opens, an open hand elsewhere,
 *              which a drag moves, and a closed one while dragging. Only this is updated as the hovered node changes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

struct GraphPointerShape: ViewModifier {
    let model: GraphCanvasModel
    /// A node or the view is being dragged.
    let isDragging: Bool

    func body(content: Content) -> some View {
        content.pointerShape(Self.cursor(isDragging: isDragging, isOverNode: model.hoveredIndex != nil))
    }

    static func cursor(isDragging: Bool, isOverNode: Bool) -> DragCursor {
        isDragging ? .closedHand : isOverNode ? .link : .openHand
    }
}
