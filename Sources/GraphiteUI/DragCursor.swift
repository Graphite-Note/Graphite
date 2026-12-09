/**
 * File: DragCursor.swift
 * ----------------------
 * Layer: UI
 * Description: The Mac pointer's shape over a handle Graphite draws itself: the drag it starts, as AppKit's own handles
 *              show (a resize arrow, an open or a closed hand).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

/// The cursor of a drag. iOS shows none: the iPad pointer takes the control's shape (`pointerHoverHighlight`).
enum DragCursor: Equatable {
    /// A divider or edge dragged left and right.
    case leftRightResize
    /// A divider or edge dragged up and down.
    case upDownResize
    /// A corner dragged both ways, at the bottom right of what it resizes.
    case bottomTrailingResize
    /// Something that is moved by dragging it, before the drag.
    case openHand
    /// Something being moved.
    case closedHand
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
}

#if os(macOS)
extension DragCursor {
    var pointerStyle: PointerStyle {
        switch self {
        case .leftRightResize: .columnResize
        case .upDownResize: .rowResize
        case .bottomTrailingResize: .frameResize(position: .bottomTrailing)
        case .openHand: .grabIdle
        case .closedHand: .grabActive
        }
    }

    /// The same shape as AppKit's cursor, for an AppKit view that sets it itself.
    var cursor: NSCursor {
        switch self {
        case .leftRightResize: .columnResize
        case .upDownResize: .rowResize
        case .bottomTrailingResize: .frameResize(position: .bottomRight, directions: .all)
        case .openHand: .openHand
        case .closedHand: .closedHand
        }
    }
}
#endif
