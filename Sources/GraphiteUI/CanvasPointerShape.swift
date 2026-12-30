/**
 * File: CanvasPointerShape.swift
 * ------------------------------
 * Layer: UI
 * Description: The Mac pointer over the canvas board: a resize arrow over a card's handles, a pointing hand over its
 *              connection dots, an open hand over what a drag moves and a closed one while it does. What is under the
 *              pointer is told by the same test a drag starts with.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

extension CanvasSession {
    /// The resize handle or connection dot a drag beginning at `viewPoint` takes hold of, the nearest within reach.
    func grabbedHandle(atViewPoint viewPoint: CGPoint) -> (drag: CanvasDrag, connectionSide: CanvasSide?)? {
        guard let node = nodeWithHandles else { return nil }
        let viewFrame = viewport.viewFrame(forBoardFrame: frame(of: node))
        var nearest: (drag: CanvasDrag, distance: CGFloat, connectionSide: CanvasSide?)?
        func consider(_ drag: CanvasDrag, at position: CGPoint, connectionSide: CanvasSide? = nil) {
            let distance = hypot(viewPoint.x - position.x, viewPoint.y - position.y)
            guard distance <= TouchMetrics.handleReach, nearest.map({ nearest in distance < nearest.distance }) ?? true else { return }
            nearest = (drag, distance, connectionSide)
        }
        let middle = viewFrame.insetBy(dx: min(TouchMetrics.handleReach, viewFrame.width * TouchMetrics.handleReachShareOfSide),
                                       dy: min(TouchMetrics.handleReach, viewFrame.height * TouchMetrics.handleReachShareOfSide))
        for handle in CanvasResizeHandle.allCases where !middle.contains(viewPoint) {
            consider(.resizing(nodeIdentifier: node.id, handle: handle, originalFrame: frame(of: node)), at: handle.position(on: viewFrame))
        }
        // A card that shares its `id` with another cannot be named by a connection.
        if node.id == node.identifierInFile {
            for side in CanvasSide.allCases { consider(.connecting, at: connectionDotPosition(for: side, ofViewFrame: viewFrame), connectionSide: side) }
        }
        return nearest.map { nearest in (nearest.drag, nearest.connectionSide) }
    }

    /// The pointer's shape at rest over `viewPoint`; nil for the arrow, or whatever a card's content shows.
    func pointerCursor(atViewPoint viewPoint: CGPoint) -> DragCursor? {
        let target = target(atViewPoint: viewPoint, includesEdges: false)
        // Reading, a drag on the empty board moves it; a card keeps the pointer its links and text give it.
        guard isWriting else { return target == nil ? .openHand : nil }
        if let grabbed = grabbedHandle(atViewPoint: viewPoint) { return Self.cursor(of: grabbed.drag) }
        // In Write a drag on the empty board selects, with the arrow.
        guard case .node(let identifier)? = target, identifier != textEdit?.nodeIdentifier else { return nil }
        return .openHand
    }

    /// The pointer's shape while the drag under way goes on.
    var draggingCursor: DragCursor? { activeDrag.flatMap(Self.cursor(of:)) }

    private static func cursor(of drag: CanvasDrag) -> DragCursor? {
        switch drag {
        case .panning, .moving: .closedHand
        case .resizing(_, let handle, _): .resize(handle)
        case .connecting: .link
        case .selecting: nil
        }
    }
}

#if os(macOS)
/// The pointer's shape over one board, changed only when it is another, so the pointer's moves draw nothing again.
@MainActor @Observable
final class CanvasPointer {
    private(set) var cursor: DragCursor?

    func show(_ newCursor: DragCursor?) {
        if cursor != newCursor { cursor = newCursor }
    }
}

struct CanvasPointerShape: ViewModifier {
    let pointer: CanvasPointer

    func body(content: Content) -> some View {
        content.pointerShape(pointer.cursor)
    }
}
#endif
