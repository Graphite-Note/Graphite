/**
 * File: DragCursor.swift
 * ----------------------
 * Layer: UI
 * Description: The Mac pointer's shape over a handle Graphite draws itself: the drag it starts, as AppKit's own handles
 *              show (a resize arrow, an open or a closed hand).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The cursor of a drag. iOS shows none: the iPad pointer takes the control's shape (`pointerHoverHighlight`).
enum DragCursor: Equatable {
    /// A divider or edge dragged left and right.
    case leftRightResize
    /// A divider or edge dragged up and down.
    case upDownResize
    /// A corner dragged both ways, at the bottom right of what it resizes.
    case bottomTrailingResize
    /// The same at the bottom left.
    case bottomLeadingResize
    /// Something that is moved by dragging it, before the drag.
    case openHand
    /// Something being moved.
    case closedHand
    /// Something a click or a drag from links to or opens: a graph's node, a card's connection dot.
    case link
    /// A handle on one of a card's sides or corners.
    case resize(CanvasResizeHandle)
}

extension View {
    /// Shows `cursor` while the Mac's pointer is over the view.
    func dragCursor(_ cursor: DragCursor) -> some View {
        #if os(macOS)
        pointerStyle(cursor.pointerStyle)
        #else
        self
        #endif
    }

    /// The same, where the pointer may also be left as it is (nil).
    func pointerShape(_ cursor: DragCursor?) -> some View {
        #if os(macOS)
        pointerStyle(cursor?.pointerStyle)
        #else
        self
        #endif
    }
}

#if os(macOS)
extension DragCursor {
    var pointerStyle: PointerStyle {
        switch self {
        case .leftRightResize: .columnResize
        case .upDownResize: .rowResize
        case .bottomTrailingResize: .frameResize(position: .bottomTrailing)
        case .bottomLeadingResize: .frameResize(position: .bottomLeading)
        case .openHand: .grabIdle
        case .closedHand: .grabActive
        case .link: .link
        case .resize(let handle): .frameResize(position: Self.resizePosition(of: handle))
        }
    }

    private static func resizePosition(of handle: CanvasResizeHandle) -> FrameResizePosition {
        switch handle {
        case .topLeft: .topLeading
        case .top: .top
        case .topRight: .topTrailing
        case .right: .trailing
        case .bottomRight: .bottomTrailing
        case .bottom: .bottom
        case .bottomLeft: .bottomLeading
        case .left: .leading
        }
    }

    /// The same shape as AppKit's cursor, for an AppKit view that sets it itself.
    var cursor: NSCursor {
        switch self {
        case .leftRightResize: .columnResize
        case .upDownResize: .rowResize
        case .bottomTrailingResize: .frameResize(position: .bottomRight, directions: .all)
        case .bottomLeadingResize: .frameResize(position: .bottomLeft, directions: .all)
        case .openHand: .openHand
        case .closedHand: .closedHand
        case .link: .pointingHand
        case .resize(let handle): .frameResize(position: Self.cursorPosition(of: handle), directions: .all)
        }
    }

    private static func cursorPosition(of handle: CanvasResizeHandle) -> NSCursor.FrameResizePosition {
        switch handle {
        case .topLeft: .topLeft
        case .top: .top
        case .topRight: .topRight
        case .right: .right
        case .bottomRight: .bottomRight
        case .bottom: .bottom
        case .bottomLeft: .bottomLeft
        case .left: .left
        }
    }
}
#endif
